"""WSGI entry point for Alwaysdata. Configure database settings in the site environment."""
import os
import sys
from pathlib import Path
from urllib.parse import quote

sys.path.insert(0, str(Path(__file__).resolve().parent))

# Keep credentials in the hosting environment, never in source control.
if not os.environ.get("DATABASE_URL"):
    required = ("MEXICO_DB_HOST", "MEXICO_DB_NAME", "MEXICO_DB_USER", "MEXICO_DB_PASSWORD")
    if not all(os.environ.get(key) for key in required):
        raise RuntimeError("Configure the PostgreSQL environment variables.")
    host, name, user, password = (os.environ[key] for key in required)
    os.environ["DATABASE_URL"] = (
        "postgresql://" + quote(user, safe="") + ":" + quote(password, safe="")
        + "@" + host + ":5432/" + quote(name, safe="")
        + "?sslmode=verify-full&sslrootcert=system"
    )

from backend.database import using_postgres
from backend.server import application, connect, initialize

if not using_postgres():
    raise RuntimeError("Configure a PostgreSQL connection.")

database = connect()
try:
    initialize(database)
finally:
    database.close()
