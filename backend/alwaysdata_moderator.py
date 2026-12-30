"""Interactive operator provisioning for the existing Alwaysdata PostgreSQL database."""
import argparse
import getpass
import os
import sys
from contextlib import closing


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--account", required=True)
    parser.add_argument("--database", required=True)
    parser.add_argument("handle")
    args = parser.parse_args()
    if not sys.stdin.isatty():
        parser.error("Ejecuta este comando en una terminal interactiva.")
    if not all(c.isalnum() or c in "_-" for c in args.account):
        parser.error("Cuenta inválida.")
    os.environ["MEXICO_DB_HOST"] = f"postgresql-{args.account}.alwaysdata.net"
    os.environ["MEXICO_DB_NAME"] = args.database
    os.environ["MEXICO_DB_USER"] = args.account
    if not os.environ.get("DATABASE_URL"):
        from urllib.parse import quote
        from pathlib import Path
        ca = Path("/etc/ssl/certs/ca-certificates.crt")
        if not ca.is_file():
            raise SystemExit("No se encontró el almacén de certificados del sistema.")
        password = getpass.getpass("Contraseña PostgreSQL de Alwaysdata: ")
        host = os.environ["MEXICO_DB_HOST"]
        os.environ["DATABASE_URL"] = (
            "postgresql://" + quote(args.account, safe="") + ":" + quote(password, safe="")
            + "@" + host + ":5432/" + quote(args.database, safe="")
            + "?sslmode=verify-full&sslrootcert=" + str(ca)
        )
    import alwaysdata_wsgi  # Configure the verified TLS connection and initialize the schema.
    from .server import connect
    with closing(connect()) as db, db:
        row = db.execute("SELECT id,handle,email FROM users WHERE lower(handle)=lower(?)", (args.handle,)).fetchone()
        if not row:
            raise SystemExit("No se encontró esa cuenta. Comprueba el seudónimo.")
        print("Cuenta encontrada:", row["handle"], "·", row["email"])
        if input("Escribe CONFIRMAR si es tu cuenta para conceder moderación: ").strip() != "CONFIRMAR":
            raise SystemExit("Cancelado.")
        db.execute("INSERT INTO moderators(user_id) VALUES(?) ON CONFLICT DO NOTHING", (row["id"],))
        print("Permiso de moderación activado.")


if __name__ == "__main__":
    main()
