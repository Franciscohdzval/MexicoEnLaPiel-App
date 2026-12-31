"""Conservative title matching for cultural elements."""
import hashlib
import json
import re
import unicodedata
from difflib import SequenceMatcher

# The bundled editorial examples are also visible in the iOS catalog.
CATALOG = (
    ("mole-poblano", "recipe", "Mole poblano", "Puebla", "Puebla"),
    ("cochinita-pibil", "recipe", "Cochinita pibil", "Yucatán", "Mérida"),
    ("oaxaca", "place", "Mercados de Oaxaca", "Oaxaca", "Oaxaca de Juárez"),
    ("bacalar", "place", "Bacalar", "Quintana Roo", "Bacalar"),
    ("agua-jamaica", "drink", "Agua de jamaica", "Veracruz", "Xalapa"),
    ("chocolate-agua", "drink", "Chocolate de agua", "Oaxaca", "Oaxaca de Juárez"),
)

# The bundled iOS catalog shares these stable IDs with the API.
from pathlib import Path
_regional = json.loads(Path(__file__).with_name("regional_catalog.json").read_text(encoding="utf-8"))
_catalog_ids = {row[0] for row in CATALOG}
CATALOG += tuple((entry["id"], entry["kind"], entry["title"], entry["regions"][0]["region"], "")
                 for entry in _regional if entry["id"] not in _catalog_ids)


def normalized(value):
    text = "".join(c for c in unicodedata.normalize("NFKD", value.casefold())
                   if not unicodedata.combining(c))
    return " ".join(re.findall(r"[a-z0-9]+", text))


def title_key(value):
    words = normalized(value).split()
    ignored = {"de", "del", "con", "el", "la", "los", "las"}
    def singular(word):
        exceptions = {"chiles": "chile", "atoles": "atole", "tamales": "tamal",
                      "frijoles": "frijol", "elotes": "elote"}
        if word in exceptions:
            return exceptions[word]
        if len(word) > 4 and word.endswith("s"):
            return word[:-1]
        return word
    return " ".join(singular(w) for w in words if w not in ignored)


def same_place(kind, region, municipality, other_region, other_municipality):
    if kind != "place":
        return True
    # A tourist attraction needs an exact municipality and state to be considered identical.
    return bool(region and municipality and normalized(region) == normalized(other_region)
                and normalized(municipality) == normalized(other_municipality))


def candidates(db, kind, title, region="", municipality="", viewer_id=None, include_private=False):
    key = title_key(title)
    if not key:
        return []
    entries = [dict(id=i, kind=k, title=t, region=r, municipality=m, status="published")
               for i, k, t, r, m in CATALOG if k == kind]
    rows = db.execute("SELECT id,user_id,payload,status FROM posts WHERE builtin=0 AND status IN ('published','pending')").fetchall()
    blocked = set() if include_private else {row[0] for row in db.execute(
        "SELECT blocked_id FROM blocks WHERE user_id=?", (viewer_id or "",))}
    for row in rows:
        if row["user_id"] in blocked:
            continue
        if row["status"] != "published" and not include_private and row["user_id"] != viewer_id:
            continue
        payload = json.loads(row["payload"])
        if payload.get("kind") == kind:
            entries.append(dict(id=row["id"], kind=kind, title=payload.get("title", ""),
                                region=payload.get("region", ""), municipality=payload.get("municipality", ""),
                                status=row["status"], private=row["status"] != "published" and row["user_id"] != viewer_id))
    results = []
    for entry in entries:
        other = title_key(entry["title"])
        exact = key == other and same_place(kind, region, municipality, entry["region"], entry["municipality"])
        prefix = len(key) >= 3 and any(word.startswith(key) for word in other.split())
        fuzzy = len(key) >= 5 and SequenceMatcher(None, key, other).ratio() >= .86
        if exact or key == other or prefix or fuzzy:
            entry["exact"] = exact
            results.append(entry)
    return sorted(results, key=lambda x: (not x["exact"], x["title"]))[:8]


def lock_identity(db, kind, title, region, municipality, postgres):
    # Serialize matching and insertion across simultaneous submissions.
    identity = "|".join((kind, title_key(title),
                         normalized(region) if kind == "place" else "",
                         normalized(municipality) if kind == "place" else ""))
    if postgres:
        number = int.from_bytes(hashlib.sha256(identity.encode()).digest()[:8], "big", signed=True)
        db.execute("SELECT pg_advisory_xact_lock(?)", (number,))
    else:
        db.execute("BEGIN IMMEDIATE")
