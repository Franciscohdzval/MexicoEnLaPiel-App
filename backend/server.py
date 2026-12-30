"""Small WSGI community API. Run behind HTTPS in production."""
import base64
import hashlib
import hmac
import io
import json
import os
import re
import secrets
import sqlite3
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
BUILTINS = ("mole-poblano", "cochinita-pibil", "oaxaca", "bacalar", "agua-jamaica", "chocolate-agua")


def connect():
    os.makedirs(os.path.dirname(os.path.abspath(DB)), exist_ok=True)
    db = sqlite3.connect(DB, timeout=15)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA foreign_keys=ON")
    db.execute("PRAGMA journal_mode=WAL")
    db.executescript("""
    CREATE TABLE IF NOT EXISTS users(id TEXT PRIMARY KEY, email TEXT UNIQUE NOT NULL,
      password TEXT NOT NULL, name TEXT NOT NULL, handle TEXT NOT NULL, bio TEXT DEFAULT '',
      city TEXT DEFAULT '', website TEXT DEFAULT '', state TEXT DEFAULT '{}');
    CREATE TABLE IF NOT EXISTS sessions(token TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS posts(id TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      payload TEXT NOT NULL, image BLOB, status TEXT NOT NULL, created INTEGER NOT NULL,
      builtin INTEGER NOT NULL DEFAULT 0, sponsored INTEGER NOT NULL DEFAULT 0, sponsor_url TEXT DEFAULT '');
    CREATE TABLE IF NOT EXISTS likes(post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, PRIMARY KEY(post_id,user_id));
    CREATE TABLE IF NOT EXISTS comments(id TEXT PRIMARY KEY, post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, message TEXT NOT NULL, created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS reports(id TEXT PRIMARY KEY, post_id TEXT REFERENCES posts(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, reason TEXT NOT NULL, created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS comment_reports(id TEXT PRIMARY KEY, comment_id TEXT REFERENCES comments(id) ON DELETE CASCADE,
      user_id TEXT REFERENCES users(id) ON DELETE CASCADE, reason TEXT NOT NULL, created INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS blocks(user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      blocked_id TEXT REFERENCES users(id) ON DELETE CASCADE, PRIMARY KEY(user_id,blocked_id));
    CREATE TABLE IF NOT EXISTS reset_tokens(token TEXT PRIMARY KEY, user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS follows(follower_id TEXT REFERENCES users(id) ON DELETE CASCADE,
      followed_id TEXT REFERENCES users(id) ON DELETE CASCADE, PRIMARY KEY(follower_id,followed_id));
    CREATE TABLE IF NOT EXISTS attempts(key TEXT PRIMARY KEY, count INTEGER NOT NULL, since INTEGER NOT NULL);
    CREATE UNIQUE INDEX IF NOT EXISTS unique_user_handle ON users(lower(handle));
    """)
    db.executemany("INSERT OR IGNORE INTO posts(id,payload,status,created,builtin) VALUES(?, '{}','published',0,1)",
                   [(x,) for x in BUILTINS])
    db.commit()
    return db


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
    row = db.execute("SELECT * FROM attempts WHERE key=?", (key,)).fetchone()
    if not row or now - row["since"] >= seconds:
        db.execute("INSERT OR REPLACE INTO attempts VALUES(?,?,?)", (key, 1, now))
        db.commit()
        return
    db.execute("UPDATE attempts SET count=count+1 WHERE key=?", (key,))
    db.commit()
    if row["count"] >= maximum:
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
               "nationwide": nationwide}
    return payload


def post_json(db, row, viewer):
    payload = json.loads(row["payload"])
    owner = db.execute("SELECT id,name,handle FROM users WHERE id=?", (row["user_id"],)).fetchone()
    count = db.execute("SELECT count(*) FROM likes WHERE post_id=?", (row["id"],)).fetchone()[0]
    liked = bool(viewer and db.execute("SELECT 1 FROM likes WHERE post_id=? AND user_id=?",
                                      (row["id"], viewer["id"])).fetchone())
    return dict(payload, id=row["id"], owner_id=row["user_id"], author=owner["name"] if owner else "",
                author_handle=owner["handle"] if owner else "", status=row["status"], created=row["created"],
                like_count=count, liked=liked, sponsored=bool(row["sponsored"]), sponsor_url=row["sponsor_url"])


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
    if path == "/health" and method == "GET":
        return 200, {"ok": True}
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
            except sqlite3.IntegrityError:
                raise APIError(409, "No se pudo crear la cuenta con esos datos.")
        else:
            row = db.execute("SELECT * FROM users WHERE email=?", (email,)).fetchone()
            if not row or not verify(password, row["password"]):
                raise APIError(401, "Correo o contraseña incorrectos.")
            user_id = row["id"]
        row = db.execute("SELECT * FROM users WHERE id=?", (user_id,)).fetchone()
        return 200, {"token": session(db, user_id), "user": public_user(row), "state": json.loads(row["state"])}
    viewer = authenticated(db, env, required=False)
    if path == "/v1/auth/logout" and method == "POST":
        authenticated(db, env)
        db.execute("DELETE FROM sessions WHERE token=?", (digest(env["HTTP_AUTHORIZATION"][7:]),))
        return 200, {"ok": True}
    if path == "/v1/me":
        user = authenticated(db, env)
        if method == "GET":
            return 200, {"user": public_user(user), "state": json.loads(user["state"])}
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
            except sqlite3.IntegrityError:
                raise APIError(409, "Ese seudónimo ya está en uso.")
            row = db.execute("SELECT * FROM users WHERE id=?", (user["id"],)).fetchone()
            return 200, {"user": public_user(row)}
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
    if path == "/v1/users" and method == "GET":
        query = search_key(parse_qs(env.get("QUERY_STRING", "")).get("q", [""])[0].strip()[:80])
        blocked = set(r[0] for r in db.execute("SELECT blocked_id FROM blocks WHERE user_id=?", (viewer["id"],))) if viewer else set()
        rows = db.execute("SELECT id,name,handle,bio,city,website FROM users ORDER BY name").fetchall()
        following = set(r[0] for r in db.execute("SELECT followed_id FROM follows WHERE follower_id=?", (viewer["id"],))) if viewer else set()
        return 200, {"users": [dict(dict(r), following=r["id"] in following) for r in rows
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
        return 200, {"person": dict(dict(row), following=following)}
    match = re.fullmatch(r"/v1/users/([^/]+)/follow", path)
    if match and method in ("PUT", "DELETE"):
        user = authenticated(db, env)
        target = match.group(1)
        if target == user["id"] or not db.execute("SELECT 1 FROM users WHERE id=?", (target,)).fetchone():
            raise APIError(400, "Usuario inválido.")
        if db.execute("SELECT 1 FROM blocks WHERE user_id=? AND blocked_id=?", (user["id"], target)).fetchone():
            raise APIError(403, "Usuario bloqueado.")
        if method == "PUT":
            db.execute("INSERT OR IGNORE INTO follows VALUES(?,?)", (user["id"], target))
        else:
            db.execute("DELETE FROM follows WHERE follower_id=? AND followed_id=?", (user["id"], target))
        return 200, {"ok": True}
    if path == "/v1/posts" and method == "GET":
        rows = db.execute("SELECT * FROM posts WHERE builtin=0 AND (status='published' OR user_id=?) "
                          "ORDER BY created DESC LIMIT 300", (viewer["id"] if viewer else "",)).fetchall()
        blocked = set(r[0] for r in db.execute("SELECT blocked_id FROM blocks WHERE user_id=?", (viewer["id"],))) if viewer else set()
        return 200, {"posts": [post_json(db, r, viewer) for r in rows if r["user_id"] not in blocked]}
    if path == "/v1/posts" and method == "POST":
        user = authenticated(db, env)
        limit(db, "post:" + user["id"], 20, 3600)
        payload = validate_post(body)
        image = image_bytes(body.get("photo", ""))
        post_id = uid()
        db.execute("INSERT INTO posts(id,user_id,payload,image,status,created) VALUES(?,?,?,?,?,?)",
                   (post_id, user["id"], json.dumps(payload), image, "pending", int(time.time())))
        row = db.execute("SELECT * FROM posts WHERE id=?", (post_id,)).fetchone()
        return 201, {"post": post_json(db, row, user)}
    if path == "/v1/engagement" and method == "GET":
        counts = {r["post_id"]: r["n"] for r in db.execute("SELECT post_id,count(*) n FROM likes GROUP BY post_id")}
        liked = [r[0] for r in db.execute("SELECT post_id FROM likes WHERE user_id=?", (viewer["id"],))] if viewer else []
        return 200, {"counts": counts, "liked": liked}
    match = re.fullmatch(r"/v1/posts/([^/]+)", path)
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
                db.execute("INSERT OR IGNORE INTO likes VALUES(?,?)", (post_id, user["id"]))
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
            db.execute("INSERT OR IGNORE INTO blocks VALUES(?,?)", (user["id"], target))
            db.execute("DELETE FROM follows WHERE (follower_id=? AND followed_id=?) OR (follower_id=? AND followed_id=?)",
                       (user["id"], target, target, user["id"]))
        else:
            db.execute("DELETE FROM blocks WHERE user_id=? AND blocked_id=?", (user["id"], target))
        return 200, {"ok": True}
    raise APIError(404, "Ruta no encontrada.")


def application(env, start_response):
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
