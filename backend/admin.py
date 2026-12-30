"""Operator-only moderation and physical-venue sponsorship commands."""
import argparse
from contextlib import closing
from urllib.parse import urlparse
from .server import connect, BUILTINS
import json

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=["queue", "show", "approve", "reject", "reports", "sponsor", "unsponsor", "remove-comment", "grant-moderator", "revoke-moderator"])
    parser.add_argument("post_id", nargs="?")
    parser.add_argument("--url", default="")
    parser.add_argument("--image-out", help="Export the submitted JPEG for human review")
    args = parser.parse_args()
    with closing(connect()) as db, db:
        if args.action == "queue":
            for row in db.execute("SELECT id,payload,created FROM posts WHERE status='pending' ORDER BY created"):
                print(row["id"], json.loads(row["payload"]).get("title"), row["created"])
        elif args.action == "reports":
            for table in ("reports", "comment_reports"):
                for row in db.execute("SELECT * FROM " + table + " ORDER BY created"):
                    print(table, dict(row))
        elif args.action in ("grant-moderator", "revoke-moderator"):
            if not args.post_id:
                parser.error("Indica el seudónimo exacto de la cuenta verificada.")
            user = db.execute("SELECT id,handle,email FROM users WHERE lower(handle)=lower(?)", (args.post_id,)).fetchone()
            if not user:
                parser.error("Cuenta no encontrada.")
            if args.action == "grant-moderator":
                db.execute("INSERT INTO moderators(user_id) VALUES(?) ON CONFLICT DO NOTHING", (user["id"],))
            else:
                db.execute("DELETE FROM moderators WHERE user_id=?", (user["id"],))
            print("Permiso actualizado para:", user["handle"], user["id"])
        elif args.action == "remove-comment":
            if not args.post_id:
                parser.error("Indica el ID del comentario.")
            db.execute("DELETE FROM comments WHERE id=?", (args.post_id,))
            print("Comentario eliminado:", args.post_id)
        else:
            row = db.execute("SELECT * FROM posts WHERE id=?", (args.post_id,)).fetchone()
            if not row:
                parser.error("Publicación no encontrada.")
            if args.action == "show":
                print(json.dumps(json.loads(row["payload"]), ensure_ascii=False, indent=2))
                print("Estado:", row["status"])
                if args.image_out and row["image"]:
                    from pathlib import Path
                    Path(args.image_out).write_bytes(row["image"])
                return
            if args.action in ("approve", "reject"):
                db.execute("UPDATE posts SET status=? WHERE id=?",
                           ("published" if args.action == "approve" else "rejected", args.post_id))
            elif args.action == "sponsor":
                kind = json.loads(row["payload"]).get("kind")
                if kind != "place" or row["builtin"]:
                    parser.error("Solo se admiten ubicaciones físicas.")
                url = urlparse(args.url)
                if url.scheme != "https" or not url.netloc or row["status"] != "published":
                    parser.error("Se requiere una URL HTTPS y una publicación aprobada.")
                db.execute("UPDATE posts SET sponsored=1,sponsor_url=? WHERE id=?", (args.url, args.post_id))
            else:
                db.execute("UPDATE posts SET sponsored=0,sponsor_url='' WHERE id=?", (args.post_id,))
            print("Actualizado:", args.post_id)

if __name__ == "__main__":
    main()
