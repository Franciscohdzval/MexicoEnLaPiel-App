"""Small WSGI community API. Run behind HTTPS in production."""
import base64
import hashlib
import hmac
import io
import json
import os
import re
import secrets
from .database import open_database, using_postgres, IntegrityError
from .duplicates import CATALOG, candidates as duplicate_candidates, lock_identity
import smtplib
import ssl
from email.message import EmailMessage
import logging
import time
import unicodedata
import uuid
from urllib.parse import urlparse, parse_qs

DB = os.environ.get("MEXICO_DB", "data/community.sqlite3")
MAX_BODY = 9_000_000
BAD = {"puta", "puto", "mierda", "pendejo", "pendeja", "cabron", "chingar", "chingada",
       "chingado", "chingadera", "verga", "joder", "coño", "culero", "culera", "culo",
       "ojete", "pinche", "mamon", "mamadas", "maricon", "imbecil", "estupido", "idiota",
       "porno", "pornografia", "putain", "merde", "connard", "salope", "fuck", "fucking",
       "shit", "bitch", "asshole", "cunt"}
# Keep original presets valid for older app builds.
AVATAR_PRESETS = ("mapache", "guajolote", "aguila", "tlacuache", "coyote", "ajolote",
                  "agave", "talavera", "sol", "jaguar", "cacao", "monarca", "colibri", "xolo")
BUILTINS = tuple(entry[0] for entry in CATALOG)
BUILTIN_IDS = frozenset(BUILTINS)
CATALOG_REVISION = "guest-oaxaca-trust-v1"


def ensure_catalog_post(db, post_id):
    """Restore a missing catalog row without accepting arbitrary client IDs."""
    if post_id not in BUILTIN_IDS:
        return
    if db.execute("SELECT 1 FROM posts WHERE id=?", (post_id,)).fetchone():
        return
    db.execute("INSERT INTO posts(id,payload,status,created,builtin) VALUES(?, '{}','published',0,1) "
               "ON CONFLICT DO NOTHING", (post_id,))


def connect():
    db = open_database(DB)
    if not using_postgres():
        initialize(db)
    return db


def initialize(db):
    from pathlib import Path
    schema = Path(__file__).with_name("schema.sql").read_text()
    if using_postgres():
        schema = schema.replace("image BLOB", "image BYTEA").replace("INTEGER", "BIGINT")
    db.executescript(schema)
    db.executemany("INSERT INTO posts(id,payload,status,created,builtin) VALUES(?, '{}','published',0,1) ON CONFLICT DO NOTHING",
                   [(x,) for x in BUILTINS])
    db.commit()


def uid():
    return str(uuid.uuid4())


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def password_hash(password, salt=None):
    salt = salt or secrets.token_hex(16)
    key = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), 310000).hex()
    return salt + ":" + key


def verify(password, stored):
    try:
        salt, _ = stored.split(":", 1)
        return hmac.compare_digest(password_hash(password, salt), stored)
    except (ValueError, TypeError):
        return False


def clean(value, maxlen=2000):
    if not isinstance(value, str) or len(value) > maxlen:
        raise APIError(400, "Texto inválido o demasiado largo.")
    return value.strip()


def search_key(value):
    return "".join(c for c in unicodedata.normalize("NFKD", value.casefold()) if not unicodedata.combining(c))


def offensive(value):
    text = unicodedata.normalize("NFKD", value.casefold())
    text = "".join(c for c in text if not unicodedata.combining(c) and unicodedata.category(c) != "Cf")
    text = text.translate(str.maketrans({"0":"o","1":"i","3":"e","4":"a","5":"s","7":"t","@":"a","$":"s"}))
    for word in BAD:
        word = "".join(c for c in unicodedata.normalize("NFKD", word) if not unicodedata.combining(c))
        pattern = r"(?<![a-z0-9])" + r"[\W_]*".join(re.escape(c) + r"{1,3}" for c in word) + r"(?![a-z0-9])"
        if re.search(pattern, text):
            return True
    return False


class APIError(Exception):
    def __init__(self, status, message):
        self.status, self.message = status, message


def require_text(value, maxlen=2000, required=True):
    value = clean(value, maxlen)
    if required and not value:
        raise APIError(400, "Falta un campo obligatorio.")
    if offensive(value):
        raise APIError(400, "El texto contiene lenguaje ofensivo u obsceno.")
    return value


def public_user(row):
    return {k: row[k] for k in ("id", "email", "name", "handle", "bio", "city", "website")}


def avatar_info(db, user_id, own=False):
    row = db.execute("SELECT preset,image,pending_image FROM user_avatars WHERE user_id=?", (user_id,)).fetchone()
    if not row:
        return {"avatar_preset": "mapache", "avatar_version": "", "avatar_pending": False}
    image = row["pending_image"] if own and row["pending_image"] else row["image"]
    preset = "photo" if own and row["pending_image"] else row["preset"]
    return {"avatar_preset": preset, "avatar_version": hashlib.sha256(bytes(image)).hexdigest()[:16] if image else "",
            "avatar_pending": bool(own and row["pending_image"])}


def save_avatar(db, user_id, body):
    if "avatar_preset" not in body and "avatar_photo" not in body:
        return
    preset = body.get("avatar_preset", "photo")
    if preset == "photo":
        if not body.get("avatar_photo"):
            raise APIError(400, "Selecciona una foto de perfil.")
        from PIL import Image
        normalized = image_bytes(body["avatar_photo"])
        with Image.open(io.BytesIO(normalized)) as photo:
            photo.thumbnail((512, 512))
            output = io.BytesIO()
            photo.save(output, "JPEG", quality=86, optimize=True)
            image = output.getvalue()
        db.execute("INSERT INTO user_avatars(user_id,preset,pending_image) VALUES(?,'mapache',?) "
                   "ON CONFLICT(user_id) DO UPDATE SET pending_image=excluded.pending_image", (user_id, image))
    elif preset in AVATAR_PRESETS:
        db.execute("INSERT INTO user_avatars(user_id,preset) VALUES(?,?) ON CONFLICT(user_id) "
                   "DO UPDATE SET preset=excluded.preset,image=NULL,pending_image=NULL", (user_id, preset))
    else:
        raise APIError(400, "Avatar inválido.")


def is_moderator(db, user_id):
    return bool(db.execute("SELECT 1 FROM moderators WHERE user_id=?", (user_id,)).fetchone())


def account_user(db, row):
    return dict(public_user(row), is_moderator=is_moderator(db, row["id"]), **avatar_info(db, row["id"], own=True))


def moderator(db, env):
    user = authenticated(db, env)
    if not is_moderator(db, user["id"]):
        raise APIError(403, "No tienes permiso para moderar.")
    return user


def session(db, user_id):
    token = secrets.token_urlsafe(32)
    db.execute("INSERT INTO sessions VALUES(?,?,?)", (digest(token), user_id, int(time.time()) + 30*86400))
    return token


def authenticated(db, env, required=True):
    auth = env.get("HTTP_AUTHORIZATION", "")
    token = auth[7:] if auth.startswith("Bearer ") else ""
    row = db.execute("SELECT users.* FROM users JOIN sessions ON users.id=sessions.user_id "
                     "WHERE sessions.token=? AND sessions.expires>?", (digest(token), int(time.time()))).fetchone()
    if not row and required:
        raise APIError(401, "Inicia sesión para continuar.")
    return row


def limit(db, key, maximum, seconds):
    now = int(time.time())
    cutoff = now - seconds
    # A single upsert keeps concurrent requests from resetting each other's counts.
    if secrets.randbelow(100) == 0:
        db.execute("DELETE FROM attempts WHERE since<?", (now - 86400,))
    row = db.execute(
        "INSERT INTO attempts(key,count,since) VALUES(?,1,?) ON CONFLICT(key) DO UPDATE SET "
        "count=CASE WHEN attempts.since<=? THEN 1 ELSE attempts.count+1 END, "
        "since=CASE WHEN attempts.since<=? THEN excluded.since ELSE attempts.since END RETURNING count",
        (key, now, cutoff, cutoff)).fetchone()
    db.commit()
    if row["count"] > maximum:
        raise APIError(429, "Demasiados intentos. Espera un momento.")


def image_bytes(value):
    try:
        from PIL import Image, ImageOps
        raw = base64.b64decode(value, validate=True)
        if len(raw) > 6_000_000:
            raise ValueError()
        Image.MAX_IMAGE_PIXELS = 20_000_000
        with Image.open(io.BytesIO(raw)) as im:
            if im.format not in ("JPEG", "PNG", "HEIC") or im.width * im.height > 20_000_000:
                raise ValueError()
            im = ImageOps.exif_transpose(im).convert("RGB")
            im.thumbnail((1600, 1600))
            out = io.BytesIO()
            im.save(out, "JPEG", quality=86, optimize=True)
            return out.getvalue()
    except Exception as exc:
        raise APIError(400, "La foto debe ser JPEG o PNG válida y menor de 6 MB.") from exc


def validate_post(body):
    if body.get("experience_confirmed") is not True:
        raise APIError(400, "Confirma que probaste el platillo o bebida o visitaste el lugar.")
    if body.get("rights_confirmed") is not True:
        raise APIError(400, "Confirma que tienes permiso para compartir la foto y el contenido.")
    kind = body.get("kind")
    if kind not in ("recipe", "drink", "place"):
        raise APIError(400, "Categoría inválida.")
    tags = body.get("tags", [])
    if not isinstance(tags, list) or not 3 <= len(tags) <= 20 or len(set(str(t) for t in tags)) < 3:
        raise APIError(400, "Selecciona al menos tres clasificadores.")
    tags = [require_text(t, 50) for t in tags]
    regions = body.get("macroregions", [])
    if not isinstance(regions, list) or any(r not in ("north", "center", "south") for r in regions):
        raise APIError(400, "Región inválida.")
    nationwide = body.get("nationwide") is True
    if kind == "place" and (regions or nationwide):
        raise APIError(400, "Un lugar necesita una ubicación exacta.")
    locations = body.get("locations", [])
    if not isinstance(locations, list) or len(locations) > 30:
        raise APIError(400, "Ubicaciones inválidas.")
    normalized = []
    for loc in locations:
        try:
            lat, lon = float(loc["latitude"]), float(loc["longitude"])
            if not (-90 <= lat <= 90 and -180 <= lon <= 180):
                raise ValueError()
            normalized.append({"id": clean(loc["id"], 150), "municipality": require_text(loc["municipality"], 100),
                               "region": require_text(loc["region"], 100), "latitude": lat, "longitude": lon})
        except (KeyError, TypeError, ValueError):
            raise APIError(400, "Ubicación inválida.")
    if not (normalized or regions or nationwide):
        raise APIError(400, "Añade una ubicación.")
    if kind == "place" and len(normalized) != 1:
        raise APIError(400, "Un lugar turístico necesita un solo punto.")
    payload = {"kind": kind, "title": require_text(body.get("title"), 120),
               "details": require_text(body.get("details"), 5000),
               "preparation": require_text(body.get("preparation", ""), 5000, kind != "place"),
               "region": require_text(body.get("region", ""), 100, False),
               "municipality": require_text(body.get("municipality", ""), 100, False),
               "tags": tags, "locations": normalized, "macroregions": list(dict.fromkeys(regions)),
               "nationwide": nationwide,
               "source_reference": require_text(body.get("source_reference", ""), 500, False),
               "community_attribution": require_text(body.get("community_attribution", ""), 200, False),
               "cultural_review": body.get("cultural_review") is True, "rights_confirmed": True,
               "experience_confirmed": True}
    return payload


def post_json(db, row, viewer):
    payload = json.loads(row["payload"])
    owner = db.execute("SELECT id,name,handle FROM users WHERE id=?", (row["user_id"],)).fetchone()
    count = db.execute("SELECT count(*) FROM likes WHERE post_id=?", (row["id"],)).fetchone()[0]
    liked = bool(viewer and db.execute("SELECT 1 FROM likes WHERE post_id=? AND user_id=?",
                                      (row["id"], viewer["id"])).fetchone())
    avatar = avatar_info(db, row["user_id"]) if owner else {}
    return dict(payload, id=row["id"], owner_id=row["user_id"], author=owner["name"] if owner else "",
                author_handle=owner["handle"] if owner else "", author_avatar=avatar.get("avatar_preset"),
                author_avatar_version=avatar.get("avatar_version"), status=row["status"], created=row["created"],
                like_count=count, liked=liked, sponsored=bool(row["sponsored"]), sponsor_url=row["sponsor_url"])


def experience_json(db, row):
    author = db.execute("SELECT name,handle FROM users WHERE id=?", (row["user_id"],)).fetchone()
    return {"id": row["id"], "post_id": row["post_id"], "author": author["name"] if author else "",
            "handle": author["handle"] if author else "", "message": row["message"],
            "rating": row["rating"], "location": json.loads(row["location"]) if row["location"] else None,
            "has_photo": bool(row["image"]), "status": row["status"], "created": row["created"]}


def origin_json(db, row):
    item = dict(row)
    item.update(rating=None, image=None)
    return dict(experience_json(db, item), is_origin=True)


def rating_summaries(db, viewer_id):
    # A member contributes at most one vote per element and per mapped location.
    # Only approved experiences on published elements enter public scores.
    rows = db.execute("SELECT e.post_id,e.user_id,e.rating,e.location FROM shared_experiences e "
                      "JOIN posts p ON p.id=e.post_id WHERE e.status='published' AND p.status='published' "
                      "AND e.rating IS NOT NULL AND e.user_id NOT IN "
                      "(SELECT blocked_id FROM blocks WHERE user_id=?) AND COALESCE(p.user_id,'') NOT IN "
                      "(SELECT blocked_id FROM blocks WHERE user_id=?) ORDER BY e.created DESC,e.id DESC",
                      (viewer_id, viewer_id)).fetchall()
    totals, locations, seen, seen_locations = {}, {}, set(), set()
    for row in rows:
        post_id, user_id, rating = row["post_id"], row["user_id"], row["rating"]
        key = (post_id, user_id)
        if key not in seen:
            seen.add(key)
            totals.setdefault(post_id, []).append(rating)
        if not row["location"]:
            continue
        place = json.loads(row["location"])
        place_key = normalized_location_key(place)
        vote_key = (post_id, user_id, place_key)
        if vote_key in seen_locations:
            continue
        seen_locations.add(vote_key)
        bucket = locations.setdefault(post_id, {}).setdefault(place_key, {"location": place, "votes": []})
        bucket["votes"].append(rating)
    return [{"post_id": post_id, "average": sum(votes) / len(votes), "count": len(votes),
             "locations": [{"location": item["location"], "average": sum(item["votes"]) / len(item["votes"]),
                            "count": len(item["votes"])} for item in locations.get(post_id, {}).values()]}
            for post_id, votes in totals.items()]


def normalized_location_key(place):
    return (search_key(place["region"]), search_key(place["municipality"]),
            round(float(place["latitude"]), 3), round(float(place["longitude"]), 3))


def experience_location(value):
    if value is None:
        return None
    if not isinstance(value, dict):
        raise APIError(400, "Ubicación inválida.")
    try:
        lat, lon = float(value["latitude"]), float(value["longitude"])
        if not (-90 <= lat <= 90 and -180 <= lon <= 180):
            raise ValueError()
        return {"id": uid(), "municipality": require_text(value["municipality"], 100),
                "region": require_text(value["region"], 100), "latitude": lat, "longitude": lon}
    except (KeyError, TypeError, ValueError):
        raise APIError(400, "Ubicación inválida.")


def shared_experience_routes(db, env, method, path, body, viewer):
    if path == "/v1/me/level" and method == "GET":
        user = authenticated(db, env)
        rows = db.execute("SELECT id,payload FROM posts WHERE user_id=? AND builtin=0 AND status='published'", (user["id"],)).fetchall()
        originals = [row["id"] for row in rows if json.loads(row["payload"]).get("experience_confirmed") is True]
        ratings = db.execute("SELECT DISTINCT e.post_id FROM shared_experiences e JOIN posts p ON p.id=e.post_id "
                             "WHERE e.user_id=? AND e.status='published' AND (e.rating BETWEEN 1 AND 5 OR TRIM(e.message)<>'') AND p.status='published'",
                             (user["id"],)).fetchall()
        return 200, {"original_ids": originals, "experience_ids": [row["post_id"] for row in ratings]}
    if path == "/v1/me/experiences" and method == "GET":
        user = authenticated(db, env)
        try:
            offset = int(parse_qs(env.get("QUERY_STRING", "")).get("offset", ["0"])[0])
            if not 0 <= offset <= 2**31 - 1:
                raise ValueError()
        except (ValueError, IndexError):
            raise APIError(400, "Página inválida.")
        rows = db.execute("SELECT * FROM shared_experiences WHERE user_id=? "
                          "ORDER BY created DESC,id DESC LIMIT 101 OFFSET ?", (user["id"], offset)).fetchall()
        return 200, {"experiences": [experience_json(db, row) for row in rows[:100]],
                     "next_offset": offset + 100 if len(rows) > 100 else None}
    if path == "/v1/experiences/locations" and method == "GET":
        rows = db.execute("SELECT e.post_id,e.location FROM shared_experiences e JOIN posts p ON p.id=e.post_id "
                          "WHERE e.status='published' AND e.location IS NOT NULL AND p.status='published' "
                          "AND e.user_id NOT IN (SELECT blocked_id FROM blocks WHERE user_id=?) "
                          "AND COALESCE(p.user_id,'') NOT IN (SELECT blocked_id FROM blocks WHERE user_id=?)",
                          (viewer["id"] if viewer else "", viewer["id"] if viewer else "")).fetchall()
        origins = db.execute("SELECT o.post_id,o.location FROM origin_proposals o JOIN posts p ON p.id=o.post_id "
                             "WHERE o.status='published' AND p.status='published' AND o.user_id NOT IN "
                             "(SELECT blocked_id FROM blocks WHERE user_id=?) AND COALESCE(p.user_id,'') NOT IN "
                             "(SELECT blocked_id FROM blocks WHERE user_id=?)",
                             (viewer["id"] if viewer else "", viewer["id"] if viewer else "")).fetchall()
        return 200, {"locations": [{"post_id": r["post_id"], "location": json.loads(r["location"])}
                                  for r in list(rows) + list(origins)]}
    origin_match = re.fullmatch(r"/v1/posts/([^/]+)/origins", path)
    if origin_match and method == "POST":
        user = authenticated(db, env)
        post_id = origin_match.group(1)
        post = db.execute("SELECT * FROM posts WHERE id=? AND status='published'", (post_id,)).fetchone()
        if not post:
            raise APIError(404, "Publicación no disponible.")
        if post["user_id"] and db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?",
                                         (user["id"], post["user_id"])).fetchone():
            raise APIError(404, "Publicación no disponible.")
        kind = (next((kind for i, kind, *_ in CATALOG if i == post_id), None)
                if post["builtin"] else json.loads(post["payload"]).get("kind"))
        if kind not in ("recipe", "drink"):
            raise APIError(400, "Solo los platillos y bebidas admiten otros orígenes.")
        location = experience_location(body.get("location"))
        if not location:
            raise APIError(400, "Selecciona la ubicación del origen.")
        message = require_text(body.get("message", ""), 2000)
        key = (search_key(location["region"]), search_key(location["municipality"]))
        for row in db.execute("SELECT location FROM origin_proposals WHERE post_id=? AND status IN ('pending','published')",
                              (post_id,)).fetchall():
            other = json.loads(row["location"])
            if key == (search_key(other["region"]), search_key(other["municipality"])):
                raise APIError(409, "Este origen ya fue propuesto.")
        limit(db, "origin:" + user["id"], 15, 3600)
        oid = uid()
        db.execute("INSERT INTO origin_proposals(id,post_id,user_id,location,message,status,created) "
                   "VALUES(?,?,?,?,?,'pending',?)", (oid, post_id, user["id"], json.dumps(location), message, int(time.time())))
        row = db.execute("SELECT * FROM origin_proposals WHERE id=?", (oid,)).fetchone()
        return 201, {"experience": origin_json(db, row)}
    match = re.fullmatch(r"/v1/posts/([^/]+)/experiences", path)
    if match and method in ("GET", "POST"):
        post_id = match.group(1)
        post = db.execute("SELECT * FROM posts WHERE id=?", (post_id,)).fetchone()
        if not post or (post["status"] != "published" and (not viewer or post["user_id"] != viewer["id"])):
            raise APIError(404, "Publicación no disponible.")
        if viewer and post["user_id"] and db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?",
                                                     (viewer["id"], post["user_id"])).fetchone():
            raise APIError(404, "Publicación no disponible.")
        if method == "GET":
            rows = db.execute("SELECT * FROM shared_experiences WHERE post_id=? AND "
                              "(status='published' OR user_id=?) AND user_id NOT IN "
                              "(SELECT blocked_id FROM blocks WHERE user_id=?) ORDER BY created DESC LIMIT 100",
                              (post_id, viewer["id"] if viewer else "", viewer["id"] if viewer else "")).fetchall()
            origins = db.execute("SELECT * FROM origin_proposals WHERE post_id=? AND "
                                 "(status='published' OR user_id=?) AND user_id NOT IN "
                                 "(SELECT blocked_id FROM blocks WHERE user_id=?) ORDER BY created DESC LIMIT 100",
                                 (post_id, viewer["id"] if viewer else "", viewer["id"] if viewer else "")).fetchall()
            return 200, {"experiences": [experience_json(db, row) for row in rows] +
                                       [origin_json(db, row) for row in origins]}
        user = authenticated(db, env)
        if post["status"] != "published":
            raise APIError(409, "La publicación aún no está disponible.")
        if (not post["builtin"] and json.loads(post["payload"]).get("kind") == "place" or
                post["builtin"] and any(i == post_id and kind == "place" for i, kind, *_ in CATALOG)) and body.get("location") is not None:
            raise APIError(400, "Un lugar turístico tiene una sola ubicación.")
        limit(db, "experience:" + user["id"], 30, 3600)
        message = require_text(body.get("message", ""), 2000, False)
        rating = body.get("rating")
        if rating is not None and (type(rating) is not int or not 1 <= rating <= 5):
            raise APIError(400, "La nota debe ser de 1 a 5.")
        location = experience_location(body.get("location"))
        image = image_bytes(body["photo"]) if body.get("photo") else None
        if not (message or rating or location or image):
            raise APIError(400, "Añade una foto, nota o ubicación.")
        eid = uid()
        db.execute("INSERT INTO shared_experiences(id,post_id,user_id,message,rating,location,image,status,created) "
                   "VALUES(?,?,?,?,?,?,?,'pending',?)",
                   (eid, post_id, user["id"], message, rating, json.dumps(location) if location else None,
                    image, int(time.time())))
        row = db.execute("SELECT * FROM shared_experiences WHERE id=?", (eid,)).fetchone()
        return 201, {"experience": experience_json(db, row)}
    match = re.fullmatch(r"/v1/experiences/([^/]+)/image", path)
    if match and method == "GET":
        row = db.execute("SELECT e.*,p.status AS post_status FROM shared_experiences e JOIN posts p ON p.id=e.post_id "
                         "WHERE e.id=?", (match.group(1),)).fetchone()
        if not row or not row["image"] or (row["status"] != "published" or row["post_status"] != "published") and (
                not viewer or (row["user_id"] != viewer["id"] and not is_moderator(db, viewer["id"]))):
            raise APIError(404, "Foto no disponible.")
        if viewer and db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?",
                                 (viewer["id"], row["user_id"])).fetchone():
            raise APIError(404, "Foto no disponible.")
        return 200, ("image/jpeg", row["image"])
    if path == "/v1/moderation/experiences" and method == "GET":
        moderator(db, env)
        rows = db.execute("SELECT * FROM shared_experiences WHERE status='pending' ORDER BY created LIMIT 100").fetchall()
        origins = db.execute("SELECT * FROM origin_proposals WHERE status='pending' ORDER BY created LIMIT 100").fetchall()
        return 200, {"experiences": [experience_json(db, row) for row in rows] +
                                   [origin_json(db, row) for row in origins]}
    match = re.fullmatch(r"/v1/moderation/experiences/([^/]+)/decision", path)
    if match and method == "POST":
        moderator(db, env)
        decision = body.get("decision")
        if decision not in ("approve", "reject"):
            raise APIError(400, "Decisión inválida.")
        origin = db.execute("SELECT id FROM origin_proposals WHERE id=?", (match.group(1),)).fetchone()
        table = "origin_proposals" if origin else "shared_experiences"
        changed = db.execute(f"UPDATE {table} SET status=? WHERE id=? AND status='pending' RETURNING id",
                             ("published" if decision == "approve" else "rejected", match.group(1))).fetchone()
        if not changed:
            raise APIError(409, "Esta experiencia ya fue revisada.")
        return 200, {"ok": True}
    return None


# Search only published community metadata. Editorial entries are bundled in the app.
REGION_STATES = {
    "north": "Baja California|Baja California Sur|Chihuahua|Coahuila|Durango|Nuevo León|Sinaloa|Sonora|Tamaulipas|Zacatecas",
    "center": "Aguascalientes|Ciudad de México|Colima|Estado de México|Guanajuato|Hidalgo|Jalisco|Michoacán|Morelos|Nayarit|Puebla|Querétaro|San Luis Potosí|Tlaxcala",
    "south": "Campeche|Chiapas|Guerrero|Oaxaca|Quintana Roo|Tabasco|Veracruz|Yucatán",
}


def discovery_matches(payload, mode, query):
    from .duplicates import normalized
    terms = normalized(query).split()
    if not terms:
        return False
    if mode == "element":
        text = " ".join([payload.get("title", "")] + payload.get("tags", []))
    else:
        fields = [payload.get("region", ""), payload.get("municipality", "")]
        for location in payload.get("locations", []):
            fields.extend([location.get("region", ""), location.get("municipality", "")])
        regions = payload.get("macroregions", [])
        for region in regions:
            fields.extend(REGION_STATES.get(region, "").split("|"))
            fields.append({"north": "Norte", "center": "Centro", "south": "Sur"}.get(region, ""))
        if payload.get("nationwide"):
            fields.extend(REGION_STATES.values())
            fields.extend(["Todo México", "Norte", "Centro", "Sur"])
        text = " ".join(fields)
    words = normalized(text).split()
    return all(any(word.startswith(term) for word in words) for term in terms)


def discovery_search(db, env, viewer):
    params = parse_qs(env.get("QUERY_STRING", ""))
    query = clean(params.get("q", [""])[0], 120)
    mode = params.get("mode", [""])[0]
    if mode not in ("element", "destination") or not query:
        raise APIError(400, "Búsqueda inválida.")
    cursor = params.get("cursor", [""])[0]
    before = None
    if cursor:
        try:
            raw = base64.urlsafe_b64decode(cursor.encode()).decode()
            stamp, post_id = json.loads(raw)
            if type(stamp) is not int or not 0 <= stamp <= 2**63 - 1 or not isinstance(post_id, str) or len(post_id) > 150:
                raise ValueError()
            before = (stamp, post_id)
        except (ValueError, TypeError, UnicodeError):
            raise APIError(400, "Cursor inválido.")
    viewer_id = viewer["id"] if viewer else ""
    limit(db, "discovery:" + (viewer_id or env.get("REMOTE_ADDR", "unknown")), 180, 60)
    extra_locations = {}
    if mode == "destination":
        for table in ("shared_experiences", "origin_proposals"):
            for row in db.execute("SELECT post_id,location FROM " + table +
                                  " WHERE status='published' AND location IS NOT NULL AND user_id NOT IN "
                                  "(SELECT blocked_id FROM blocks WHERE user_id=?)", (viewer_id,)).fetchall():
                extra_locations.setdefault(row["post_id"], []).append(json.loads(row["location"]))
    found = []
    while len(found) < 21:
        condition = " AND (created<? OR (created=? AND id<?))" if before else ""
        args = (viewer_id,) + ((before[0], before[0], before[1]) if before else ())
        rows = db.execute("SELECT id,user_id,payload,status,created,sponsored,sponsor_url FROM posts "
                          "WHERE builtin=0 AND status='published' AND COALESCE(user_id,'') NOT IN "
                          "(SELECT blocked_id FROM blocks WHERE user_id=?)" + condition +
                          " ORDER BY created DESC,id DESC LIMIT 200", args).fetchall()
        if not rows:
            break
        for row in rows:
            payload = json.loads(row["payload"])
            if payload.get("kind") != "place" and row["id"] in extra_locations:
                payload["locations"] = payload.get("locations", []) + extra_locations[row["id"]]
            if discovery_matches(payload, mode, query):
                result = dict(row)
                result["payload"] = json.dumps(payload)
                found.append(result)
                if len(found) == 21:
                    break
        before = (rows[-1]["created"], rows[-1]["id"])
        if len(rows) < 200:
            break
    page = found[:20]
    next_cursor = None
    if len(found) > 20:
        last = page[-1]
        next_cursor = base64.urlsafe_b64encode(json.dumps([last["created"], last["id"]]).encode()).decode()
    return {"posts": [post_json(db, row, viewer) for row in page], "next_cursor": next_cursor}


def route(env, db):
    method, path = env["REQUEST_METHOD"], env.get("PATH_INFO", "")
    body = {}
    if method in ("POST", "PUT", "PATCH"):
        try:
            size = int(env.get("CONTENT_LENGTH") or "0")
            if size > MAX_BODY or size < 0:
                raise APIError(413, "Solicitud demasiado grande.")
            body = json.loads(env["wsgi.input"].read(size) or b"{}")
            if not isinstance(body, dict):
                raise ValueError()
        except (ValueError, UnicodeDecodeError):
            raise APIError(400, "JSON inválido.")
    # Only published discovery reads are public. Every mutation and private route
    # continues to require a session, including new routes by default.
    public_read = method == "GET" and (
        path in ("/v1/posts", "/v1/engagement", "/v1/ratings/summary", "/v1/experiences/locations", "/v1/discovery/search")
        or (path != "/v1/posts/similar" and re.fullmatch(r"/v1/posts/[^/]+(?:/(?:image|comments|experiences))?", path))
        or re.fullmatch(r"/v1/experiences/[^/]+/image", path)
    )
    requires_session = path.startswith("/v1/") and not path.startswith("/v1/auth/") and not public_read
    viewer = authenticated(db, env, required=requires_session)
    catalog_action = re.fullmatch(r"/v1/posts/([^/]+)/(like|comments|report|experiences|origins)", path)
    if catalog_action and method in ("GET", "POST", "PUT", "DELETE"):
        ensure_catalog_post(db, catalog_action.group(1))
    experience_response = shared_experience_routes(db, env, method, path, body, viewer)
    if experience_response is not None:
        return experience_response
    if path == "/v1/discovery/search" and method == "GET":
        return 200, discovery_search(db, env, viewer)
    if path == "/health" and method == "GET":
        return 200, {"ok": True, "catalog_revision": CATALOG_REVISION}
    if path == "/v1/auth/reset-request" and method == "POST":
        limit(db, "reset:" + env.get("REMOTE_ADDR", "unknown"), 10, 3600)
        if not os.environ.get("MEXICO_SMTP_HOST") or not os.environ.get("MEXICO_MAIL_FROM"):
            raise APIError(503, "La recuperación por correo todavía no está configurada.")
        email = clean(body.get("email", ""), 254).lower()
        user = db.execute("SELECT id FROM users WHERE email=?", (email,)).fetchone()
        if user:
            token = secrets.token_urlsafe(32)
            db.execute("DELETE FROM reset_tokens WHERE user_id=?", (user["id"],))
            db.execute("INSERT INTO reset_tokens VALUES(?,?,?)", (digest(token), user["id"], int(time.time()) + 1800))
            db.commit()
            message = EmailMessage()
            message["From"] = os.environ["MEXICO_MAIL_FROM"]
            message["To"] = email
            message["Subject"] = "México en la Piel: recuperar contraseña"
            message.set_content("Copia este código en la opción de recuperación de la app. Caduca en 30 minutos.\n\n" + token)
            try:
                with smtplib.SMTP(os.environ["MEXICO_SMTP_HOST"], int(os.environ.get("MEXICO_SMTP_PORT", "587")), timeout=10) as smtp:
                    smtp.starttls(context=ssl.create_default_context())
                    if os.environ.get("MEXICO_SMTP_USER"):
                        smtp.login(os.environ["MEXICO_SMTP_USER"], os.environ.get("MEXICO_SMTP_PASSWORD", ""))
                    smtp.send_message(message)
            except Exception:
                logging.exception("Password recovery email delivery failed")
        return 200, {"ok": True}
    if path == "/v1/auth/reset-confirm" and method == "POST":
        limit(db, "reset-confirm:" + env.get("REMOTE_ADDR", "unknown"), 30, 600)
        token = clean(body.get("token", ""), 200)
        password = body.get("password", "")
        if not isinstance(password, str) or not 8 <= len(password) <= 128:
            raise APIError(400, "La contraseña debe tener entre 8 y 128 caracteres.")
        row = db.execute("SELECT * FROM reset_tokens WHERE token=? AND expires>?", (digest(token), int(time.time()))).fetchone()
        if not row:
            raise APIError(400, "Código inválido o caducado.")
        db.execute("UPDATE users SET password=? WHERE id=?", (password_hash(password), row["user_id"]))
        db.execute("DELETE FROM reset_tokens WHERE user_id=?", (row["user_id"],))
        db.execute("DELETE FROM sessions WHERE user_id=?", (row["user_id"],))
        return 200, {"ok": True}
    if path in ("/v1/auth/register", "/v1/auth/login") and method == "POST":
        limit(db, "auth:" + env.get("REMOTE_ADDR", "unknown"), 30, 600)
        email = clean(body.get("email", ""), 254).lower()
        password = body.get("password", "")
        if not re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", email) or not isinstance(password, str) or not 8 <= len(password) <= 128:
            raise APIError(400, "Correo o contraseña inválidos. Usa al menos 8 caracteres.")
        if path.endswith("register"):
            name = require_text(body.get("name", ""), 80)
            handle = clean(body.get("handle", ""), 30)
            if not re.fullmatch(r"[A-Za-z0-9._]{3,30}", handle) or offensive(handle):
                raise APIError(400, "Seudónimo inválido.")
            user_id = uid()
            try:
                db.execute("INSERT INTO users(id,email,password,name,handle) VALUES(?,?,?,?,?)",
                           (user_id, email, password_hash(password), name, handle))
            except IntegrityError:
                raise APIError(409, "No se pudo crear la cuenta con esos datos.")
        else:
            row = db.execute("SELECT * FROM users WHERE email=?", (email,)).fetchone()
            if not row or not verify(password, row["password"]):
                raise APIError(401, "Correo o contraseña incorrectos.")
            user_id = row["id"]
        row = db.execute("SELECT * FROM users WHERE id=?", (user_id,)).fetchone()
        return 200, {"token": session(db, user_id), "user": account_user(db, row), "state": json.loads(row["state"])}
    viewer = authenticated(db, env, required=False)
    if path == "/v1/auth/logout" and method == "POST":
        authenticated(db, env)
        db.execute("DELETE FROM sessions WHERE token=?", (digest(env["HTTP_AUTHORIZATION"][7:]),))
        return 200, {"ok": True}
    if path == "/v1/me":
        user = authenticated(db, env)
        if method == "GET":
            return 200, {"user": account_user(db, user), "state": json.loads(user["state"])}
        if method == "DELETE":
            db.execute("DELETE FROM users WHERE id=?", (user["id"],))
            return 200, {"ok": True}
        if method == "PATCH":
            name = require_text(body.get("name", user["name"]), 80)
            handle = clean(body.get("handle", user["handle"]), 30)
            if not re.fullmatch(r"[A-Za-z0-9._]{3,30}", handle) or offensive(handle):
                raise APIError(400, "Seudónimo inválido.")
            bio = require_text(body.get("bio", ""), 500, False)
            city = require_text(body.get("city", ""), 100, False)
            website = clean(body.get("website", ""), 500)
            if website and urlparse(website).scheme != "https":
                raise APIError(400, "El sitio web debe usar HTTPS.")
            try:
                db.execute("UPDATE users SET name=?,handle=?,bio=?,city=?,website=? WHERE id=?",
                           (name, handle, bio, city, website, user["id"]))
            except IntegrityError:
                raise APIError(409, "Ese seudónimo ya está en uso.")
            save_avatar(db, user["id"], body)
            row = db.execute("SELECT * FROM users WHERE id=?", (user["id"],)).fetchone()
            return 200, {"user": account_user(db, row)}
    if path == "/v1/me/password" and method == "POST":
        user = authenticated(db, env)
        limit(db, "password:" + user["id"], 10, 600)
        current, password = body.get("current", ""), body.get("password", "")
        if not isinstance(current, str) or not verify(current, user["password"]):
            raise APIError(400, "La contraseña actual es incorrecta.")
        if not isinstance(password, str) or not 8 <= len(password) <= 128:
            raise APIError(400, "La contraseña debe tener entre 8 y 128 caracteres.")
        db.execute("UPDATE users SET password=? WHERE id=?", (password_hash(password), user["id"]))
        db.execute("DELETE FROM sessions WHERE user_id=? AND token<>?", (user["id"], digest(env["HTTP_AUTHORIZATION"][7:])))
        db.execute("DELETE FROM reset_tokens WHERE user_id=?", (user["id"],))
        return 200, {"ok": True}
    if path == "/v1/me/state" and method == "PUT":
        user = authenticated(db, env)
        if len(json.dumps(body)) > 1_000_000 or set(body) - {"journal", "saved"}:
            raise APIError(400, "Estado inválido.")
        db.execute("UPDATE users SET state=? WHERE id=?", (json.dumps(body), user["id"]))
        return 200, {"ok": True}
    if path == "/v1/blocked" and method == "GET":
        user = authenticated(db, env)
        rows = db.execute("SELECT users.id,users.name,users.handle,users.bio,users.city,users.website FROM blocks "
                          "JOIN users ON users.id=blocks.blocked_id WHERE blocks.user_id=?", (user["id"],))
        return 200, {"users": [dict(dict(row), following=False) for row in rows]}
    match = re.fullmatch(r"/v1/users/([^/]+)/avatar", path)
    if match and method == "GET":
        target = match.group(1)
        if viewer and db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?", (viewer["id"], target)).fetchone():
            raise APIError(404, "Perfil no disponible.")
        row = db.execute("SELECT image,pending_image FROM user_avatars WHERE user_id=?", (target,)).fetchone()
        image = (row["pending_image"] if viewer and viewer["id"] == target and row and row["pending_image"]
                 else row["image"] if row else None)
        if not image:
            raise APIError(404, "Foto no disponible.")
        return 200, ("image/jpeg", bytes(image))
    if path == "/v1/moderation/avatars" and method == "GET":
        moderator(db, env)
        rows = db.execute("SELECT u.id,u.name,u.handle,a.pending_image FROM users u JOIN user_avatars a ON a.user_id=u.id "
                          "WHERE a.pending_image IS NOT NULL ORDER BY u.name LIMIT 100").fetchall()
        return 200, {"avatars": [{"id": row["id"], "name": row["name"], "handle": row["handle"],
                                  "version": hashlib.sha256(bytes(row["pending_image"])).hexdigest()[:16]} for row in rows]}
    match = re.fullmatch(r"/v1/moderation/avatars/([^/]+)/(image|decision)", path)
    if match:
        moderator(db, env)
        target, action = match.groups()
        row = db.execute("SELECT pending_image FROM user_avatars WHERE user_id=?", (target,)).fetchone()
        if not row or not row["pending_image"]:
            raise APIError(404, "Foto pendiente no disponible.")
        if action == "image" and method == "GET":
            version = hashlib.sha256(bytes(row["pending_image"])).hexdigest()[:16]
            requested = parse_qs(env.get("QUERY_STRING", "")).get("version", [""])[0]
            if requested != version:
                raise APIError(409, "La foto cambió. Vuelve a abrir la revisión.")
            return 200, ("image/jpeg", bytes(row["pending_image"]))
        if action == "decision" and method == "POST":
            decision = body.get("decision")
            if decision not in ("approve", "reject"):
                raise APIError(400, "Decisión inválida.")
            version = hashlib.sha256(bytes(row["pending_image"])).hexdigest()[:16]
            if body.get("version") != version:
                raise APIError(409, "La foto cambió. Vuelve a abrir la revisión.")
            if decision == "approve":
                changed = db.execute("UPDATE user_avatars SET preset='photo',image=pending_image,pending_image=NULL "
                                     "WHERE user_id=? AND pending_image=? RETURNING user_id", (target, row["pending_image"])).fetchone()
            else:
                changed = db.execute("UPDATE user_avatars SET pending_image=NULL WHERE user_id=? AND pending_image=? RETURNING user_id",
                                     (target, row["pending_image"])).fetchone()
            if not changed:
                raise APIError(409, "La foto cambió. Vuelve a abrir la revisión.")
            return 200, {"ok": True}
    if path == "/v1/users" and method == "GET":
        query = search_key(parse_qs(env.get("QUERY_STRING", "")).get("q", [""])[0].strip()[:80])
        blocked = set(r[0] for r in db.execute("SELECT blocked_id FROM blocks WHERE user_id=?", (viewer["id"],))) if viewer else set()
        rows = db.execute("SELECT id,name,handle,bio,city,website FROM users ORDER BY name").fetchall()
        following = set(r[0] for r in db.execute("SELECT followed_id FROM follows WHERE follower_id=?", (viewer["id"],))) if viewer else set()
        return 200, {"users": [dict(dict(r), following=r["id"] in following, **avatar_info(db, r["id"])) for r in rows
                              if r["id"] not in blocked and (not query or query in search_key(r["name"] + " " + r["handle"]))][:100]}
    match = re.fullmatch(r"/v1/users/([^/]+)", path)
    if match and method == "GET":
        target = match.group(1)
        if viewer and db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?", (viewer["id"], target)).fetchone():
            raise APIError(404, "Perfil no disponible.")
        row = db.execute("SELECT id,name,handle,bio,city,website FROM users WHERE id=?", (target,)).fetchone()
        if not row:
            raise APIError(404, "Perfil no disponible.")
        following = bool(viewer and db.execute("SELECT 1 FROM follows WHERE follower_id=? AND followed_id=?",
                                               (viewer["id"], target)).fetchone())
        return 200, {"person": dict(dict(row), following=following, **avatar_info(db, target))}
    match = re.fullmatch(r"/v1/users/([^/]+)/follow", path)
    if match and method in ("PUT", "DELETE"):
        user = authenticated(db, env)
        target = match.group(1)
        if target == user["id"] or not db.execute("SELECT 1 FROM users WHERE id=?", (target,)).fetchone():
            raise APIError(400, "Usuario inválido.")
        if db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?", (user["id"], target)).fetchone():
            raise APIError(403, "Usuario bloqueado.")
        if method == "PUT":
            db.execute("INSERT INTO follows VALUES(?,?) ON CONFLICT DO NOTHING", (user["id"], target))
        else:
            db.execute("DELETE FROM follows WHERE follower_id=? AND followed_id=?", (user["id"], target))
        return 200, {"ok": True}
    if path == "/v1/moderation/posts" and method == "GET":
        reviewer = moderator(db, env)
        rows = db.execute("SELECT * FROM posts WHERE status='pending' AND builtin=0 ORDER BY created ASC LIMIT 100").fetchall()
        return 200, {"posts": [post_json(db, row, reviewer) for row in rows]}
    match = re.fullmatch(r"/v1/moderation/posts/([^/]+)/(image|decision)", path)
    if match:
        reviewer = moderator(db, env)
        post_id, action = match.groups()
        row = db.execute("SELECT * FROM posts WHERE id=? AND builtin=0", (post_id,)).fetchone()
        if not row:
            raise APIError(404, "Publicación no disponible.")
        if action == "image" and method == "GET":
            if not row["image"]:
                raise APIError(404, "Imagen no disponible.")
            return 200, ("image/jpeg", row["image"])
        if action == "decision" and method == "POST":
            decision = body.get("decision")
            if decision not in ("approve", "reject"):
                raise APIError(400, "Decisión inválida.")
            if decision == "approve" and json.loads(row["payload"]).get("cultural_review") and body.get("cultural_review_confirmed") is not True:
                raise APIError(400, "Confirma la revisión del consentimiento y la atribución cultural.")
            status = "published" if decision == "approve" else "rejected"
            # Conditional update prevents conflicting reviews from overwriting one another.
            changed = db.execute("UPDATE posts SET status=? WHERE id=? AND status='pending' RETURNING id",
                                 (status, post_id)).fetchone()
            if not changed:
                raise APIError(409, "Esta publicación ya fue revisada.")
            db.execute("INSERT INTO moderation_decisions VALUES(?,?,?,?,?)",
                       (uid(), post_id, reviewer["id"], decision, int(time.time())))
            return 200, {"ok": True}
    if path == "/v1/posts/similar" and method == "GET":
        # Published catalog entries are public. Pending entries remain private to their author.
        user = viewer
        params = parse_qs(env.get("QUERY_STRING", ""))
        kind = clean(params.get("kind", [""])[0], 20)
        title = clean(params.get("title", [""])[0], 120)
        region = clean(params.get("region", [""])[0], 100)
        municipality = clean(params.get("municipality", [""])[0], 100)
        if kind not in ("recipe", "drink", "place"):
            raise APIError(400, "Categoría inválida.")
        if len(title) < 3:
            return 200, {"matches": []}
        limit(db, "similar:" + (user["id"] if user else env.get("REMOTE_ADDR", "unknown")), 120, 60)
        return 200, {"matches": duplicate_candidates(db, kind, title, region, municipality, user["id"] if user else None)}
    if path == "/v1/posts" and method == "GET":
        rows = db.execute("SELECT * FROM posts WHERE builtin=0 AND (status='published' OR user_id=?) "
                          "AND COALESCE(user_id,'') NOT IN (SELECT blocked_id FROM blocks WHERE user_id=?) "
                          "ORDER BY created DESC LIMIT 300", (viewer["id"] if viewer else "", viewer["id"] if viewer else "")).fetchall()
        return 200, {"posts": [post_json(db, r, viewer) for r in rows]}
    match = re.fullmatch(r"/v1/posts/([^/]+)/confirm-experience", path)
    if match and method == "POST":
        user = authenticated(db, env)
        row = db.execute("SELECT payload FROM posts WHERE id=? AND user_id=? AND builtin=0 AND status IN ('published','pending')", (match.group(1), user["id"])).fetchone()
        if not row:
            raise APIError(404, "Publicación no disponible.")
        payload = json.loads(row["payload"])
        payload["experience_confirmed"] = True
        db.execute("UPDATE posts SET payload=? WHERE id=? AND user_id=?", (json.dumps(payload), match.group(1), user["id"]))
        return 200, {"ok": True}
    if path == "/v1/posts" and method == "POST":
        user = authenticated(db, env)
        limit(db, "post:" + user["id"], 20, 3600)
        payload = validate_post(body)
        lock_identity(db, payload["kind"], payload["title"], payload["region"], payload["municipality"], using_postgres())
        matches = duplicate_candidates(db, payload["kind"], payload["title"], payload["region"],
                                       payload["municipality"], user["id"], include_private=True)
        if any(match["exact"] for match in matches):
            raise APIError(409, "Este elemento ya existe o está en revisión. Busca la publicación existente para aportar un comentario.")
        image = image_bytes(body.get("photo", ""))
        post_id = uid()
        db.execute("INSERT INTO posts(id,user_id,payload,image,status,created) VALUES(?,?,?,?,?,?)",
                   (post_id, user["id"], json.dumps(payload), image, "pending", int(time.time())))
        row = db.execute("SELECT * FROM posts WHERE id=?", (post_id,)).fetchone()
        return 201, {"post": post_json(db, row, user)}
    if path == "/v1/engagement" and method == "GET":
        viewer_id = viewer["id"] if viewer else ""
        visible = "(p.status='published' OR p.user_id=?) AND COALESCE(p.user_id,'') NOT IN (SELECT blocked_id FROM blocks WHERE user_id=?)"
        counts = {r["post_id"]: r["n"] for r in db.execute(
            "SELECT l.post_id,count(*) n FROM likes l JOIN posts p ON p.id=l.post_id WHERE " + visible + " GROUP BY l.post_id",
            (viewer_id, viewer_id))}
        liked = [r[0] for r in db.execute("SELECT l.post_id FROM likes l JOIN posts p ON p.id=l.post_id WHERE l.user_id=? AND " + visible,
                                         (viewer_id, viewer_id, viewer_id))] if viewer else []
        return 200, {"counts": counts, "liked": liked}
    if path == "/v1/ratings/summary" and method == "GET":
        return 200, {"ratings": rating_summaries(db, viewer["id"] if viewer else "")}
    match = re.fullmatch(r"/v1/posts/([^/]+)", path)
    if match and method == "GET":
        row = db.execute("SELECT * FROM posts WHERE id=? AND builtin=0", (match.group(1),)).fetchone()
        if not row or (row["status"] != "published" and (not viewer or row["user_id"] != viewer["id"])):
            raise APIError(404, "Publicación no disponible.")
        if viewer and db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?", (viewer["id"], row["user_id"])).fetchone():
            raise APIError(404, "Publicación no disponible.")
        return 200, {"post": post_json(db, row, viewer)}
    if match and method == "DELETE":
        user = authenticated(db, env)
        row = db.execute("SELECT user_id,builtin FROM posts WHERE id=?", (match.group(1),)).fetchone()
        if not row or row["builtin"] or row["user_id"] != user["id"]:
            raise APIError(404, "Publicación no disponible.")
        db.execute("DELETE FROM posts WHERE id=?", (match.group(1),))
        return 200, {"ok": True}
    match = re.fullmatch(r"/v1/posts/([^/]+)/(image|like|comments|report)", path)
    if match:
        post_id, action = match.groups()
        post = db.execute("SELECT * FROM posts WHERE id=?", (post_id,)).fetchone()
        if viewer and post and post["user_id"] and db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?", (viewer["id"], post["user_id"])).fetchone():
            raise APIError(404, "Publicación no disponible.")
        if not post or (post["status"] != "published" and (not viewer or post["user_id"] != viewer["id"])):
            raise APIError(404, "Publicación no disponible.")
        if action == "image" and method == "GET":
            if not post["image"]:
                raise APIError(404, "Imagen no disponible.")
            return 200, ("image/jpeg", post["image"])
        if action == "like" and method in ("PUT", "DELETE"):
            user = authenticated(db, env)
            if method == "PUT":
                db.execute("INSERT INTO likes VALUES(?,?) ON CONFLICT DO NOTHING", (post_id, user["id"]))
            else:
                db.execute("DELETE FROM likes WHERE post_id=? AND user_id=?", (post_id, user["id"]))
            return 200, {"ok": True}
        if action == "comments" and method == "GET":
            rows = db.execute("SELECT comments.*,users.name FROM comments JOIN users ON users.id=comments.user_id "
                              "WHERE post_id=? AND user_id NOT IN (SELECT blocked_id FROM blocks WHERE user_id=?) "
                              "ORDER BY created LIMIT 200", (post_id, viewer["id"] if viewer else ""))
            return 200, {"comments": [{"id": r["id"], "author": r["name"], "message": r["message"],
                                       "created": r["created"]} for r in rows]}
        if action == "comments" and method == "POST":
            user = authenticated(db, env)
            limit(db, "comment:" + user["id"], 60, 3600)
            message = require_text(body.get("message", ""), 1000)
            db.execute("INSERT INTO comments VALUES(?,?,?,?,?)", (uid(), post_id, user["id"], message, int(time.time())))
            return 201, {"ok": True}
        if action == "report" and method == "POST":
            user = authenticated(db, env)
            limit(db, "report:" + user["id"], 30, 3600)
            reason = require_text(body.get("reason", ""), 500)
            db.execute("INSERT INTO reports VALUES(?,?,?,?,?)", (uid(), post_id, user["id"], reason, int(time.time())))
            return 201, {"ok": True}
    match = re.fullmatch(r"/v1/comments/([^/]+)/report", path)
    if match and method == "POST":
        user = authenticated(db, env)
        comment_id = match.group(1)
        if not db.execute("SELECT 1 FROM comments WHERE id=?", (comment_id,)).fetchone():
            raise APIError(404, "Comentario no disponible.")
        limit(db, "report:" + user["id"], 30, 3600)
        reason = require_text(body.get("reason", ""), 500)
        db.execute("INSERT INTO comment_reports VALUES(?,?,?,?,?)", (uid(), comment_id, user["id"], reason, int(time.time())))
        return 201, {"ok": True}
    match = re.fullmatch(r"/v1/users/([^/]+)/block", path)
    if match and method in ("PUT", "DELETE"):
        user = authenticated(db, env)
        target = match.group(1)
        if target == user["id"] or not db.execute("SELECT 1 FROM users WHERE id=?", (target,)).fetchone():
            raise APIError(400, "Usuario inválido.")
        if method == "PUT":
            db.execute("INSERT INTO blocks VALUES(?,?) ON CONFLICT DO NOTHING", (user["id"], target))
            db.execute("DELETE FROM follows WHERE (follower_id=? AND followed_id=?) OR (follower_id=? AND followed_id=?)",
                       (user["id"], target, target, user["id"]))
        else:
            db.execute("DELETE FROM blocks WHERE user_id=? AND blocked_id=?", (user["id"], target))
        return 200, {"ok": True}
    raise APIError(404, "Ruta no encontrada.")


def application(env, start_response):
    # Enable only when the API is reachable solely through the trusted proxy.
    if os.environ.get("MEXICO_TRUST_PROXY") == "1":
        import ipaddress
        forwarded = env.get("HTTP_X_FORWARDED_FOR", "").split(",")[-1].strip()
        try:
            env["REMOTE_ADDR"] = str(ipaddress.ip_address(forwarded))
        except ValueError:
            pass
    db = connect()
    try:
        with db:
            status, value = route(env, db)
    except APIError as exc:
        status, value = exc.status, {"error": exc.message}
        # Persist rate-limit counters even when a request is rejected.
        if status == 429:
            db.commit()
    except Exception:
        status, value = 500, {"error": "Error interno. Inténtalo más tarde."}
    finally:
        db.close()
    if isinstance(value, tuple):
        content_type, data = value
    else:
        content_type, data = "application/json; charset=utf-8", json.dumps(value, ensure_ascii=False).encode()
    names = {200:"OK",201:"Created",400:"Bad Request",401:"Unauthorized",404:"Not Found",
             403:"Forbidden",409:"Conflict",413:"Payload Too Large",429:"Too Many Requests",503:"Service Unavailable",500:"Internal Server Error"}
    start_response(str(status) + " " + names.get(status, "Error"),
                   [("Content-Type", content_type), ("Content-Length", str(len(data))),
                    ("Cache-Control", "no-store"), ("X-Content-Type-Options", "nosniff")])
    return [data]


if __name__ == "__main__":
    from wsgiref.simple_server import make_server
    with make_server("127.0.0.1", int(os.environ.get("PORT", "8080")), application) as server:
        print("Development API on http://127.0.0.1:8080")
        server.serve_forever()
