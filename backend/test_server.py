"""Integration tests against the WSGI application and an isolated SQLite database."""
from contextlib import closing
import base64
import io
import json
import os
import subprocess
import sys
from unittest.mock import patch
import tempfile
import unittest
from pathlib import Path
from PIL import Image
from . import server


class CommunityTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.old_db = server.DB
        server.DB = str(Path(self.temp.name) / "test.sqlite3")

    def tearDown(self):
        server.DB = self.old_db
        self.temp.cleanup()

    def call(self, method, path, body=None, token=None):
        data = json.dumps(body).encode() if body is not None else b""
        path, _, query = path.partition("?")
        env = {"REQUEST_METHOD": method, "PATH_INFO": path, "QUERY_STRING": query, "CONTENT_LENGTH": str(len(data)),
               "wsgi.input": io.BytesIO(data), "REMOTE_ADDR": "127.0.0.1"}
        if token:
            env["HTTP_AUTHORIZATION"] = "Bearer " + token
        response = []
        raw = b"".join(server.application(env, lambda status, headers: response.append((status, dict(headers)))))
        status = int(response[0][0].split()[0])
        value = json.loads(raw) if response[0][1]["Content-Type"].startswith("application/json") else raw
        return status, value

    def register(self, n):
        status, data = self.call("POST", "/v1/auth/register", {
            "email": f"user{n}@example.com", "password": "a strong password",
            "name": f"Persona {n}", "handle": f"persona{n}"})
        self.assertEqual(status, 200, data)
        return data["token"], data["user"]["id"]

    def post_body(self):
        image = io.BytesIO()
        Image.new("RGB", (30, 30), "red").save(image, "PNG")
        return {"experience_confirmed": True, "rights_confirmed": True, "kind": "place", "title": "Museo regional", "region": "Oaxaca",
                "municipality": "Oaxaca de Juárez", "details": "Un museo de historia local.",
                "preparation": "", "tags": ["Cultural", "Museo", "Histórico"],
                "locations": [{"id": "p1", "municipality": "Oaxaca de Juárez", "region": "Oaxaca",
                               "latitude": 17.07, "longitude": -96.72}],
                "macroregions": [], "nationwide": False,
                "photo": base64.b64encode(image.getvalue()).decode()}

    def test_cultural_level_counts_only_confirmed_published_originals_and_unique_opinions(self):
        admin, admin_id = self.register(1)
        author, _ = self.register(2)
        other, _ = self.register(3)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        self.assertEqual(self.call("GET", "/v1/me/level")[0], 401)
        self.assertEqual(self.call("POST", "/v1/posts", dict(self.post_body(), experience_confirmed=False), author)[0], 400)
        status, response = self.call("POST", "/v1/posts", self.post_body(), author)
        self.assertEqual(status, 201)
        post_id = response["post"]["id"]
        self.assertEqual(self.call("GET", "/v1/me/level", token=author)[1]["original_ids"], [])
        self.assertEqual(self.call("POST", f"/v1/posts/{post_id}/confirm-experience", token=other)[0], 404)
        self.assertEqual(self.call("POST", f"/v1/moderation/posts/{post_id}/decision", {"decision": "approve"}, admin)[0], 200)
        for body in ({"rating": 4}, {"message": "Una tradición familiar"}):
            status, result = self.call("POST", "/v1/posts/mole-poblano/experiences", body, author)
            self.assertEqual(status, 201)
            eid = result["experience"]["id"]
            self.assertEqual(self.call("POST", f"/v1/moderation/experiences/{eid}/decision", {"decision": "approve"}, admin)[0], 200)
        level = self.call("GET", "/v1/me/level", token=author)[1]
        self.assertEqual(level["original_ids"], [post_id])
        self.assertEqual(level["experience_ids"], ["mole-poblano"])
        # Legacy contributions require the author's explicit confirmation.
        with closing(server.connect()) as db, db:
            db.execute("UPDATE posts SET payload=? WHERE id=?", (json.dumps({"kind": "place"}), post_id))
        self.assertEqual(self.call("GET", "/v1/me/level", token=author)[1]["original_ids"], [])
        self.assertEqual(self.call("POST", f"/v1/posts/{post_id}/confirm-experience", token=author)[0], 200)
        self.assertEqual(self.call("GET", "/v1/me/level", token=author)[1]["original_ids"], [post_id])

    def test_discovery_search_paginates_and_respects_visibility(self):
        author, author_id = self.register(1)
        reader, reader_id = self.register(2)
        with closing(server.connect()) as db, db:
            for i in range(25):
                payload = {"kind": "recipe", "title": f"Quesadilla {i}", "tags": ["Maíz"],
                           "region": "Puebla", "municipality": "Puebla", "locations": []}
                db.execute("INSERT INTO posts(id,user_id,payload,status,created) VALUES(?,?,?,'published',?)",
                           (f"search-{i:02}", author_id, json.dumps(payload), 100))
            db.execute("INSERT INTO posts(id,user_id,payload,status,created) VALUES(?,?,?,'pending',?)",
                       ("hidden", author_id, json.dumps(payload), 101))
        status, page = self.call("GET", "/v1/discovery/search?mode=destination&q=Puebla", token=reader)
        self.assertEqual(status, 200)
        self.assertEqual(len(page["posts"]), 20)
        self.assertNotIn("hidden", [p["id"] for p in page["posts"]])
        from urllib.parse import quote
        status, last = self.call("GET", "/v1/discovery/search?mode=destination&q=Puebla&cursor=" + quote(page["next_cursor"]), token=reader)
        self.assertEqual(status, 200)
        self.assertEqual(len(last["posts"]), 5)
        self.assertIsNone(last["next_cursor"])
        self.assertEqual(len({p["id"] for p in page["posts"] + last["posts"]}), 25)
        self.assertEqual(len(self.call("GET", "/v1/discovery/search?mode=element&q=quesadilla", token=reader)[1]["posts"]), 20)
        self.assertEqual(self.call("GET", "/v1/discovery/search?mode=element&q=Bacalar", token=reader)[1]["posts"], [])
        self.assertEqual(self.call("GET", "/v1/discovery/search?mode=element&q=x&cursor=invalid")[0], 400)
        self.call("PUT", f"/v1/users/{author_id}/block", token=reader)
        self.assertEqual(self.call("GET", "/v1/discovery/search?mode=destination&q=Puebla", token=reader)[1]["posts"], [])

    def test_rate_limit_resets_and_enforces_exact_boundary(self):
        with closing(server.connect()) as db:
            server.limit(db, "test-limit", 2, 60)
            server.limit(db, "test-limit", 2, 60)
            with self.assertRaises(server.APIError) as error:
                server.limit(db, "test-limit", 2, 60)
            self.assertEqual(error.exception.status, 429)
            db.execute("UPDATE attempts SET since=0 WHERE key='test-limit'")
            db.commit()
            server.limit(db, "test-limit", 2, 60)

    def test_public_rating_summary_uses_approved_unique_votes_and_locations(self):
        admin, admin_id = self.register(1)
        first, first_id = self.register(2)
        second, second_id = self.register(3)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        place = {"id": "puebla", "municipality": "Puebla", "region": "Puebla", "latitude": 19.04, "longitude": -98.20}
        other = {"id": "oaxaca", "municipality": "Oaxaca de Juárez", "region": "Oaxaca", "latitude": 17.07, "longitude": -96.72}
        ids = []
        for token, score, location in ((first, 2, place), (first, 5, place), (second, 3, other), (second, 1, place)):
            status, result = self.call("POST", "/v1/posts/mole-poblano/experiences", {"rating": score, "location": location}, token)
            self.assertEqual(status, 201, result)
            ids.append(result["experience"]["id"])
        with closing(server.connect()) as db, db:
            for index, experience_id in enumerate(ids):
                db.execute("UPDATE shared_experiences SET created=? WHERE id=?", (100 + index, experience_id))
        for experience_id in ids[:3]:
            self.assertEqual(self.call("POST", f"/v1/moderation/experiences/{experience_id}/decision", {"decision": "approve"}, admin)[0], 200)
        self.assertEqual(self.call("GET", "/v1/ratings/summary")[0], 200)
        status, result = self.call("GET", "/v1/ratings/summary", token=admin)
        self.assertEqual(status, 200)
        summary = result["ratings"][0]
        self.assertEqual((summary["post_id"], summary["count"], summary["average"]), ("mole-poblano", 2, 4))
        self.assertEqual(sorted((r["location"]["region"], r["average"], r["count"]) for r in summary["locations"]),
                         [("Oaxaca", 3, 1), ("Puebla", 5, 1)])
        self.assertEqual(self.call("PUT", f"/v1/users/{first_id}/block", token=admin)[0], 200)
        summary = self.call("GET", "/v1/ratings/summary", token=admin)[1]["ratings"][0]
        self.assertEqual((summary["count"], summary["average"]), (1, 3))

    def test_blocked_authors_and_pending_engagement_are_not_exposed(self):
        admin, admin_id = self.register(1)
        author, author_id = self.register(2)
        viewer, _ = self.register(3)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        status, result = self.call("POST", "/v1/posts", self.post_body(), author)
        self.assertEqual(status, 201)
        post_id = result["post"]["id"]
        self.assertEqual(self.call("PUT", f"/v1/posts/{post_id}/like", token=author)[0], 200)
        self.assertNotIn(post_id, self.call("GET", "/v1/engagement", token=viewer)[1]["counts"])
        self.assertEqual(self.call("POST", f"/v1/moderation/posts/{post_id}/decision", {"decision": "approve"}, admin)[0], 200)
        self.assertEqual(self.call("GET", f"/v1/posts/{post_id}", token=viewer)[0], 200)
        self.assertEqual(self.call("PUT", f"/v1/users/{author_id}/block", token=viewer)[0], 200)
        self.assertEqual(self.call("GET", f"/v1/posts/{post_id}", token=viewer)[0], 404)
        self.assertNotIn(post_id, self.call("GET", "/v1/engagement", token=viewer)[1]["counts"])
        self.assertNotIn(post_id, [p["id"] for p in self.call("GET", "/v1/posts", token=viewer)[1]["posts"]])


    def test_profile_avatars_are_private_until_reviewed(self):
        admin, admin_id = self.register(1)
        author, author_id = self.register(2)
        other, _ = self.register(3)
        photo = self.post_body()["photo"]
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        status, result = self.call("PATCH", "/v1/me", {"avatar_preset": "mapache"}, author)
        self.assertEqual(status, 200, result)
        self.assertEqual(result["user"]["avatar_preset"], "mapache")
        for preset in ("guajolote", "aguila", "tlacuache", "coyote", "ajolote", "colibri", "jaguar", "xolo", "monarca"):
            status, result = self.call("PATCH", "/v1/me", {"avatar_preset": preset}, author)
            self.assertEqual(status, 200, result)
            self.assertEqual(result["user"]["avatar_preset"], preset)
        status, result = self.call("PATCH", "/v1/me", {"avatar_preset": "talavera"}, author)
        self.assertEqual(status, 200, result)
        self.assertEqual(result["user"]["avatar_preset"], "talavera")
        self.assertEqual(self.call("PATCH", "/v1/me", {"avatar_preset": "invalid"}, author)[0], 400)
        status, result = self.call("PATCH", "/v1/me", {"avatar_preset": "photo", "avatar_photo": photo}, author)
        self.assertEqual(status, 200, result)
        self.assertTrue(result["user"]["avatar_pending"])
        avatar = f"/v1/users/{author_id}/avatar"
        review = f"/v1/moderation/avatars/{author_id}"
        self.assertEqual(self.call("GET", avatar, token=author)[0], 200)
        self.assertEqual(self.call("GET", avatar, token=other)[0], 404)
        self.assertEqual(self.call("GET", "/v1/moderation/avatars", token=other)[0], 403)
        self.assertEqual(self.call("POST", review + "/decision", {"decision": "approve"}, other)[0], 403)
        self.assertEqual(len(self.call("GET", "/v1/moderation/avatars", token=admin)[1]["avatars"]), 1)
        version = self.call("GET", "/v1/moderation/avatars", token=admin)[1]["avatars"][0]["version"]
        self.assertEqual(self.call("GET", review + "/image?version=" + version, token=admin)[0], 200)
        self.assertEqual(self.call("GET", review + "/image?version=stale", token=admin)[0], 409)
        self.assertEqual(self.call("POST", review + "/decision", {"decision": "approve", "version": "stale"}, admin)[0], 409)
        self.assertEqual(self.call("POST", review + "/decision", {"decision": "approve", "version": version}, admin)[0], 200)
        self.assertEqual(self.call("GET", avatar, token=other)[0], 200)
        person = self.call("GET", f"/v1/users/{author_id}", token=other)[1]["person"]
        self.assertEqual(person["avatar_preset"], "photo")
        self.assertTrue(person["avatar_version"])
        self.assertEqual(self.call("PATCH", "/v1/me", {"avatar_preset": "agave"}, author)[0], 200)
        self.assertEqual(self.call("GET", avatar, token=other)[0], 404)

    def test_moderator_permissions(self):
        admin, admin_id = self.register(1)
        author, _ = self.register(2)
        _, data = self.call("POST", "/v1/posts", self.post_body(), author)
        post_id = data["post"]["id"]
        root = "/v1/moderation/posts"
        self.assertEqual(self.call("GET", root)[0], 401)
        self.assertEqual(self.call("GET", root, token=author)[0], 403)
        self.assertEqual(self.call("GET", root + f"/{post_id}/image", token=author)[0], 403)
        self.assertEqual(self.call("POST", root + f"/{post_id}/decision", {"decision": "approve"}, author)[0], 403)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        self.assertTrue(self.call("GET", "/v1/me", token=admin)[1]["user"]["is_moderator"])
        self.assertEqual(len(self.call("GET", root, token=admin)[1]["posts"]), 1)
        self.assertEqual(self.call("GET", root + f"/{post_id}/image", token=admin)[0], 200)
        self.assertEqual(self.call("POST", root + f"/{post_id}/decision", {"decision": "approve"}, admin)[0], 200)
        self.assertEqual(self.call("POST", root + f"/{post_id}/decision", {"decision": "reject"}, admin)[0], 409)
        self.assertEqual(len(self.call("GET", "/v1/posts", token=author)[1]["posts"]), 1)
        with closing(server.connect()) as db, db:
            db.execute("DELETE FROM moderators WHERE user_id=?", (admin_id,))
        self.assertEqual(self.call("GET", root, token=admin)[0], 403)

    def test_duplicate_names_and_private_pending(self):
        from .duplicates import title_key
        self.assertEqual(title_key("Quesadillas de pollo"), title_key("quesadillas con pollo"))
        self.assertEqual(title_key("Quesadilla de pollo"), title_key("quesadillas con pollo"))
        self.assertNotEqual(title_key("quesadillas sin pollo"), title_key("quesadillas con pollo"))
        author, _ = self.register(1)
        other, _ = self.register(2)
        body = dict(self.post_body(), kind="recipe", title="Quesadillas de pollo", preparation="Cocinar y servir.")
        status, result = self.call("POST", "/v1/posts", body, author)
        self.assertEqual(status, 201, result)
        self.assertEqual(self.call("POST", "/v1/posts", dict(body, title="Quesadillas con pollo"), other)[0], 409)
        from urllib.parse import urlencode
        query = urlencode({"kind": "recipe", "title": "quesadillas con pollo"})
        self.assertEqual(self.call("GET", "/v1/posts/similar?" + query, token=other)[1]["matches"], [])
        self.assertTrue(self.call("GET", "/v1/posts/similar?" + query, token=author)[1]["matches"][0]["exact"])
        with closing(server.connect()) as db, db:
            db.execute("UPDATE posts SET status='published' WHERE id=?", (result["post"]["id"],))
        self.assertTrue(self.call("GET", "/v1/posts/similar?" + query, token=other)[1]["matches"][0]["exact"])
        self.assertEqual(self.call("POST", "/v1/posts", dict(body, title="Quesadillas con queso"), other)[0], 201)

    def test_public_partial_catalog_lookup(self):
        token, _ = self.register(1)
        query_mole = "/v1/posts/similar?kind=recipe&title=Mole"
        self.assertEqual(self.call("GET", query_mole)[0], 401)
        status, response = self.call("GET", query_mole, token=token)
        self.assertEqual(status, 200)
        mole = next(match for match in response["matches"] if match["id"] == "mole-poblano")
        self.assertFalse(mole["exact"])
        self.assertIn("mole-amarillo-oaxaca", [match["id"] for match in response["matches"]])
        body = dict(self.post_body(), kind="recipe", title="Quesadillas de pollo", preparation="Cocinar.")
        self.assertEqual(self.call("POST", "/v1/posts", body, token)[0], 201)
        query = "/v1/posts/similar?kind=recipe&title=Quesadillas"
        self.assertEqual(self.call("GET", query)[0], 401)
        self.assertTrue(self.call("GET", query, token=token)[1]["matches"])

    def test_duplicate_places_are_scoped_to_city(self):
        token, _ = self.register(1)
        body = self.post_body()
        self.assertEqual(self.call("POST", "/v1/posts", body, token)[0], 201)
        self.assertEqual(self.call("POST", "/v1/posts", dict(body, title="Museo de textiles"), token)[0], 201)
        self.assertEqual(self.call("POST", "/v1/posts", dict(body, municipality="Mérida", region="Yucatán"), token)[0], 201)
        self.assertEqual(self.call("POST", "/v1/posts", body, token)[0], 409)

    def test_builtin_duplicate(self):
        token, _ = self.register(1)
        body = dict(self.post_body(), kind="drink", title="Chocolate de agua", preparation="Batir y servir.")
        self.assertEqual(self.call("POST", "/v1/posts", body, token)[0], 409)

    def test_shared_experiences_moderation_and_locations(self):
        admin, admin_id = self.register(1)
        author, _ = self.register(2)
        reader, _ = self.register(3)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        path = "/v1/posts/mole-poblano/experiences"
        photo = self.post_body()["photo"]
        location = {"municipality": "Oaxaca de Juárez", "region": "Oaxaca", "latitude": 17.07, "longitude": -96.72}
        self.assertEqual(self.call("POST", path, {"message": "Hola"})[0], 401)
        self.assertEqual(self.call("POST", path, {"rating": 6}, author)[0], 400)
        self.assertEqual(self.call("POST", path, {"message": "pendejo"}, author)[0], 400)
        self.assertEqual(self.call("POST", path, {"photo": "invalid"}, author)[0], 400)
        self.assertEqual(self.call("POST", "/v1/posts/bacalar/experiences", {"location": location}, author)[0], 400)
        status, response = self.call("POST", path, {"photo": photo, "location": location, "rating": 4,
                                                     "message": "Una receta familiar"}, author)
        self.assertEqual(status, 201, response)
        eid = response["experience"]["id"]
        self.assertEqual(self.call("GET", path, token=reader)[1]["experiences"], [])
        self.assertEqual(len(self.call("GET", path, token=author)[1]["experiences"]), 1)
        self.assertEqual(self.call("GET", f"/v1/experiences/{eid}/image", token=reader)[0], 404)
        self.assertEqual(self.call("GET", f"/v1/experiences/{eid}/image", token=admin)[0], 200)
        self.assertEqual(self.call("GET", "/v1/experiences/locations", token=reader)[1]["locations"], [])
        self.assertEqual(self.call("GET", "/v1/moderation/experiences", token=reader)[0], 403)
        decision = f"/v1/moderation/experiences/{eid}/decision"
        self.assertEqual(self.call("POST", decision, {"decision": "approve"}, reader)[0], 403)
        self.assertEqual(self.call("POST", decision, {"decision": "approve"}, admin)[0], 200)
        self.assertEqual(self.call("POST", decision, {"decision": "reject"}, admin)[0], 409)
        self.assertEqual(len(self.call("GET", path, token=reader)[1]["experiences"]), 1)
        self.assertEqual(self.call("GET", f"/v1/experiences/{eid}/image", token=reader)[0], 200)
        self.assertEqual(self.call("GET", "/v1/experiences/locations", token=reader)[1]["locations"][0]["post_id"], "mole-poblano")
        self.assertEqual(self.call("POST", path, {"photo": photo}, author)[0], 201)

    def test_tasting_in_another_state_keeps_the_same_catalog_item(self):
        admin, admin_id = self.register(1)
        author, _ = self.register(2)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        path = "/v1/posts/caldo-tlalpeno/experiences"
        locations = [
            {"municipality": "Tlalpan", "region": "Ciudad de México", "latitude": 19.29, "longitude": -99.17},
            {"municipality": "Puebla", "region": "Puebla", "latitude": 19.04, "longitude": -98.20},
        ]
        for location in locations:
            status, response = self.call("POST", path, {"rating": 5, "location": location}, author)
            self.assertEqual(status, 201, response)
            eid = response["experience"]["id"]
            self.assertEqual(self.call("POST", f"/v1/moderation/experiences/{eid}/decision",
                                       {"decision": "approve"}, admin)[0], 200)
        status, response = self.call("GET", "/v1/experiences/locations", token=author)
        self.assertEqual(status, 200)
        self.assertEqual({row["location"]["region"] for row in response["locations"]
                          if row["post_id"] == "caldo-tlalpeno"}, {"Ciudad de México", "Puebla"})
        with closing(server.connect()) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) AS n FROM posts WHERE id=?",
                                        ("caldo-tlalpeno",)).fetchone()["n"], 1)

    def test_origin_proposals_are_moderated_separately_from_tastings(self):
        admin, admin_id = self.register(1)
        author, _ = self.register(2)
        reader, _ = self.register(3)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        location = {"municipality": "Puebla", "region": "Puebla", "latitude": 19.04, "longitude": -98.20}
        path = "/v1/posts/caldo-tlalpeno/origins"
        self.assertEqual(self.call("POST", path, {"location": location, "message": "Historia regional"})[0], 401)
        self.assertEqual(self.call("POST", "/v1/posts/bacalar/origins",
                                   {"location": location, "message": "Historia regional"}, author)[0], 400)
        status, response = self.call("POST", path, {"location": location, "message": "Tradición familiar"}, author)
        self.assertEqual(status, 201, response)
        self.assertTrue(response["experience"]["is_origin"])
        oid = response["experience"]["id"]
        self.assertEqual(self.call("POST", path, {"location": location, "message": "Otra fuente"}, author)[0], 409)
        self.assertEqual(self.call("GET", "/v1/posts/caldo-tlalpeno/experiences", token=reader)[1]["experiences"], [])
        self.assertEqual(self.call("GET", "/v1/experiences/locations", token=reader)[1]["locations"], [])
        self.assertEqual(self.call("POST", f"/v1/moderation/experiences/{oid}/decision",
                                   {"decision": "approve"}, reader)[0], 403)
        self.assertEqual(self.call("POST", f"/v1/moderation/experiences/{oid}/decision",
                                   {"decision": "approve"}, admin)[0], 200)
        entries = self.call("GET", "/v1/posts/caldo-tlalpeno/experiences", token=reader)[1]["experiences"]
        self.assertTrue(entries[0]["is_origin"])
        self.assertIsNone(entries[0]["rating"])
        self.assertEqual(self.call("GET", "/v1/experiences/locations", token=reader)[1]["locations"][0]["post_id"],
                         "caldo-tlalpeno")

    def test_personal_experiences_are_private_and_paginated(self):
        first, first_id = self.register(1)
        second, _ = self.register(2)
        path = "/v1/posts/mole-poblano/experiences"
        self.assertEqual(self.call("POST", path, {"rating": 4}, first)[0], 201)
        self.assertEqual(self.call("POST", path, {"rating": 2}, second)[0], 201)
        self.assertEqual(self.call("GET", "/v1/me/experiences")[0], 401)
        status, page = self.call("GET", "/v1/me/experiences", token=first)
        self.assertEqual(status, 200)
        self.assertEqual([item["rating"] for item in page["experiences"]], [4])
        self.assertIsNone(page["next_offset"])
        self.assertEqual(self.call("GET", "/v1/me/experiences?offset=-1", token=first)[0], 400)
        with closing(server.connect()) as db, db:
            for i in range(101):
                db.execute("INSERT INTO shared_experiences(id,post_id,user_id,message,status,created) "
                           "VALUES(?,?,?,?,'pending',?)",
                           (f"test-{i}", "mole-poblano", first_id, "", i))
        page = self.call("GET", "/v1/me/experiences", token=first)[1]
        self.assertEqual(len(page["experiences"]), 100)
        self.assertEqual(page["next_offset"], 100)
        last = self.call("GET", "/v1/me/experiences?offset=100", token=first)[1]
        self.assertEqual(len(last["experiences"]), 2)
        self.assertIsNone(last["next_offset"])

    def test_guest_discovery_and_private_routes(self):
        token, _ = self.register(1)
        for path in ("/v1/posts", "/v1/engagement", "/v1/experiences/locations",
                     "/v1/ratings/summary", "/v1/posts/mole-poblano/experiences",
                     "/v1/posts/mole-poblano/comments"):
            self.assertEqual(self.call("GET", path)[0], 200, path)
        for path in ("/v1/posts/similar?kind=recipe&title=Mole", "/v1/users", "/v1/me",
                     "/v1/me/experiences", "/v1/moderation/posts"):
            self.assertEqual(self.call("GET", path)[0], 401, path)
            self.assertNotEqual(self.call("GET", path, token=token)[0], 401, path)
        for method, path in (("POST", "/v1/posts"), ("PUT", "/v1/posts/mole-poblano/like"),
                             ("POST", "/v1/posts/mole-poblano/comments"),
                             ("POST", "/v1/posts/mole-poblano/experiences")):
            self.assertEqual(self.call(method, path, {})[0], 401, path)
        self.assertEqual(self.call("GET", "/health")[0], 200)

    def test_guest_cannot_read_pending_content_and_cultural_review_is_enforced(self):
        admin, admin_id = self.register(1)
        author, _ = self.register(2)
        with closing(server.connect()) as db, db:
            db.execute("INSERT INTO moderators(user_id) VALUES(?)", (admin_id,))
        body = dict(self.post_body(), cultural_review=True, community_attribution="Comunidad local")
        self.assertEqual(self.call("POST", "/v1/posts", dict(body, rights_confirmed=False), author)[0], 400)
        status, result = self.call("POST", "/v1/posts", body, author)
        self.assertEqual(status, 201)
        post_id = result["post"]["id"]
        for suffix in ("", "/image", "/comments", "/experiences"):
            self.assertEqual(self.call("GET", f"/v1/posts/{post_id}{suffix}")[0], 404)
        decision = f"/v1/moderation/posts/{post_id}/decision"
        self.assertEqual(self.call("POST", decision, {"decision": "approve"}, admin)[0], 400)
        self.assertEqual(self.call("POST", decision, {"decision": "approve", "cultural_review_confirmed": True}, admin)[0], 200)
        status, result = self.call("GET", f"/v1/posts/{post_id}")
        self.assertEqual(status, 200)
        self.assertEqual(result["post"]["community_attribution"], "Comunidad local")

    def test_missing_regional_catalog_rows_are_restored_for_interactions(self):
        reader, _ = self.register(1)
        with closing(server.connect()) as db, db:
            db.execute("DELETE FROM posts WHERE id IN (?, ?)", ("tlayuda", "tacos-pastor"))
        # Simulate a long-running PostgreSQL worker whose startup seed predates the catalog.
        with patch.object(server, "initialize", return_value=None):
            path = "/v1/posts/tlayuda/like"
            self.assertEqual(self.call("PUT", path)[0], 401)
            self.assertEqual(self.call("PUT", path, token=reader)[0], 200)
            self.assertEqual(self.call("PUT", path, token=reader)[0], 200)
            self.assertEqual(self.call("GET", "/v1/engagement", token=reader)[1]["counts"]["tlayuda"], 1)
            self.assertEqual(self.call("DELETE", path, token=reader)[0], 200)
            self.assertEqual(self.call("GET", "/v1/posts/tacos-pastor/comments", token=reader)[0], 200)
            self.assertEqual(self.call("POST", "/v1/posts/tacos-pastor/experiences", {"rating": 4}, reader)[0], 201)
            self.assertEqual(self.call("PUT", "/v1/posts/unknown-catalog-id/like", token=reader)[0], 404)
            with closing(server.connect()) as db:
                self.assertIsNone(db.execute("SELECT 1 FROM posts WHERE id=?", ("unknown-catalog-id",)).fetchone())
        self.assertEqual(self.call("GET", "/health")[1]["catalog_revision"], server.CATALOG_REVISION)

    def test_auth_and_private_state(self):
        token, _ = self.register(1)
        self.assertEqual(self.call("GET", "/v1/me")[0], 401)
        self.assertEqual(self.call("PUT", "/v1/me/state", {"journal": "YWJj", "saved": ""}, token)[0], 200)
        self.assertEqual(self.call("GET", "/v1/me", token=token)[1]["state"]["journal"], "YWJj")
        self.assertEqual(self.call("PATCH", "/v1/me", {"name": "Nueva", "handle": "persona1"}, token)[0], 200)
        self.assertEqual(self.call("DELETE", "/v1/me", token=token)[0], 200)
        self.assertEqual(self.call("GET", "/v1/me", token=token)[0], 401)

    def test_moderation_and_shared_interactions(self):
        owner, owner_id = self.register(1)
        reader, reader_id = self.register(2)
        body = self.post_body()
        status, data = self.call("POST", "/v1/posts", body, owner)
        self.assertEqual(status, 201, data)
        post_id = data["post"]["id"]
        self.assertEqual(data["post"]["status"], "pending")
        self.assertEqual(self.call("GET", "/v1/posts", token=reader)[1]["posts"], [])
        self.assertEqual(len(self.call("GET", "/v1/posts", token=owner)[1]["posts"]), 1)
        self.assertEqual(self.call("GET", f"/v1/posts/{post_id}/image", token=reader)[0], 404)
        with closing(server.connect()) as db, db:
            db.execute("UPDATE posts SET status='published' WHERE id=?", (post_id,))
        status, image = self.call("GET", f"/v1/posts/{post_id}/image", token=reader)
        self.assertEqual(status, 200)
        self.assertTrue(image.startswith(b"\xff\xd8"))
        self.assertEqual(self.call("PUT", f"/v1/posts/{post_id}/like", token=reader)[0], 200)
        self.assertEqual(self.call("GET", "/v1/engagement", token=reader)[1]["counts"][post_id], 1)
        self.assertEqual(self.call("POST", f"/v1/posts/{post_id}/comments", {"message": "Muy interesante"}, reader)[0], 201)
        comments = self.call("GET", f"/v1/posts/{post_id}/comments", token=reader)[1]["comments"]
        self.assertEqual(len(comments), 1)
        self.assertEqual(self.call("POST", f"/v1/comments/{comments[0]['id']}/report", {"reason": "Revisar"}, owner)[0], 201)
        self.assertEqual(self.call("POST", f"/v1/posts/{post_id}/report", {"reason": "Revisar"}, reader)[0], 201)
        self.assertEqual(self.call("PUT", f"/v1/users/{owner_id}/follow", token=reader)[0], 200)
        self.assertTrue(self.call("GET", f"/v1/users/{owner_id}", token=reader)[1]["person"]["following"])
        self.assertEqual(self.call("PUT", f"/v1/users/{owner_id}/block", token=reader)[0], 200)
        self.assertEqual(self.call("GET", "/v1/posts", token=reader)[1]["posts"], [])

    def test_reject_invalid_content(self):
        token, _ = self.register(1)
        body = self.post_body()
        for change in ({"photo": ""}, {"details": "Texto pendejo"}, {"tags": ["Museo"]},
                       {"locations": []}, {"nationwide": True}):
            status, _ = self.call("POST", "/v1/posts", dict(body, **change), token)
            self.assertEqual(status, 400, change)
        self.assertTrue(server.offensive("p.e.n.d.e.j.o"))
        self.assertFalse(server.offensive("Una receta de cacao"))

    def test_password_change_and_owner_deletion(self):
        owner, _ = self.register(1)
        reader, _ = self.register(2)
        status, data = self.call("POST", "/v1/posts", self.post_body(), owner)
        self.assertEqual(status, 201)
        post_id = data["post"]["id"]
        self.assertEqual(self.call("DELETE", f"/v1/posts/{post_id}", token=reader)[0], 404)
        self.assertEqual(self.call("DELETE", f"/v1/posts/{post_id}", token=owner)[0], 200)
        self.assertEqual(self.call("POST", "/v1/me/password", {"current": "wrong", "password": "new password"}, owner)[0], 400)
        self.assertEqual(self.call("POST", "/v1/me/password", {"current": "a strong password", "password": "new password"}, owner)[0], 200)
        self.assertEqual(self.call("POST", "/v1/auth/login", {"email": "user1@example.com", "password": "new password"})[0], 200)

    def test_email_recovery(self):
        token, _ = self.register(1)
        with patch.dict(os.environ, {"MEXICO_SMTP_HOST": "smtp.example.com", "MEXICO_MAIL_FROM": "support@example.com"}):
            with patch.object(server.smtplib, "SMTP") as smtp:
                status, _ = self.call("POST", "/v1/auth/reset-request", {"email": "user1@example.com"})
                self.assertEqual(status, 200)
                message = smtp.return_value.__enter__.return_value.send_message.call_args.args[0]
                code = message.get_content().strip().split()[-1]
        self.assertEqual(self.call("POST", "/v1/auth/reset-confirm", {"token": code, "password": "new password"})[0], 200)
        self.assertEqual(self.call("GET", "/v1/me", token=token)[0], 401)
        self.assertEqual(self.call("POST", "/v1/auth/reset-confirm", {"token": code, "password": "new password"})[0], 400)

    def test_operator_sponsorship(self):
        token, _ = self.register(1)
        _, data = self.call("POST", "/v1/posts", self.post_body(), token)
        post_id = data["post"]["id"]
        env = dict(os.environ, MEXICO_DB=server.DB)
        def admin(*args):
            return subprocess.run([sys.executable, "-m", "backend.admin", *args], env=env, capture_output=True, text=True)
        self.assertNotEqual(admin("sponsor", post_id, "--url", "https://example.com").returncode, 0)
        self.assertEqual(admin("approve", post_id).returncode, 0)
        self.assertEqual(admin("sponsor", post_id, "--url", "https://example.com").returncode, 0)
        post = self.call("GET", "/v1/posts", token=token)[1]["posts"][0]
        self.assertTrue(post["sponsored"])
        self.assertEqual(post["sponsor_url"], "https://example.com")
        self.assertEqual(admin("unsponsor", post_id).returncode, 0)

    def test_failed_logins_are_rate_limited(self):
        for _ in range(30):
            status, _ = self.call("POST", "/v1/auth/login", {"email": "missing@example.com", "password": "bad password"})
            self.assertEqual(status, 401)
        self.assertEqual(self.call("POST", "/v1/auth/login", {"email": "missing@example.com", "password": "bad password"})[0], 429)


if __name__ == "__main__":
    unittest.main()
