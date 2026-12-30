"""One-time offline copy to an empty PostgreSQL database. Never overwrites users."""
import argparse
import os
import sqlite3
from pathlib import Path
from .database import using_postgres
from .server import connect, initialize

TABLES = ("users", "posts", "likes", "comments", "reports", "comment_reports", "blocks", "follows")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", help="Path to a SQLite backup")
    parser.add_argument("--confirm-empty-target", action="store_true", required=True)
    args = parser.parse_args()
    if not using_postgres():
        parser.error("Set DATABASE_URL to the destination PostgreSQL URL.")
    source = sqlite3.connect(Path(args.source).resolve().as_uri() + "?mode=ro", uri=True)
    source.row_factory = sqlite3.Row
    target = connect()
    try:
        initialize(target)
        source.execute("BEGIN")
        with target:
            for table in TABLES:
                condition = " WHERE builtin=0" if table == "posts" else ""
                if target.execute("SELECT COUNT(*) FROM " + table + condition).fetchone()[0]:
                    raise SystemExit("Destination is not empty: " + table)
            for table in TABLES:
                condition = " WHERE builtin=0" if table == "posts" else ""
                for row in source.execute("SELECT * FROM " + table + condition):
                    columns = list(row.keys())
                    sql = "INSERT INTO " + table + " (" + ",".join(columns) + ") VALUES (" + ",".join("?" for _ in columns) + ")"
                    target.execute(sql, tuple(row))
            print("Copy completed. Sessions and reset tokens were not copied; users must sign in again.")
    finally:
        source.close()
        target.close()

if __name__ == "__main__":
    main()
