"""Run the same API integration suite against a disposable PostgreSQL database.
Set MEXICO_TEST_POSTGRES_URL to a database where the test user can create schemas.
"""
import os
import unittest
import uuid
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit
from unittest.mock import patch
from . import test_server, server


@unittest.skipUnless(os.environ.get("MEXICO_TEST_POSTGRES_URL"), "PostgreSQL test URL not configured")
class PostgresTests(test_server.CommunityTests):
    def setUp(self):
        import psycopg
        from psycopg import sql
        self.url = os.environ["MEXICO_TEST_POSTGRES_URL"]
        self.schema = "test_" + uuid.uuid4().hex
        with psycopg.connect(self.url, autocommit=True) as db:
            db.execute(sql.SQL("CREATE SCHEMA {}").format(sql.Identifier(self.schema)))
        parts = urlsplit(self.url)
        query = dict(parse_qsl(parts.query))
        query["options"] = "-csearch_path=" + self.schema
        scoped = urlunsplit(parts._replace(query=urlencode(query)))
        self.env = patch.dict(os.environ, {"DATABASE_URL": scoped})
        self.env.start()
        db = server.connect()
        try:
            server.initialize(db)
        finally:
            db.close()

    def tearDown(self):
        import psycopg
        from psycopg import sql
        self.env.stop()
        with psycopg.connect(self.url, autocommit=True) as db:
            db.execute(sql.SQL("DROP SCHEMA {} CASCADE").format(sql.Identifier(self.schema)))

    def test_sqlite_migration(self):
        import subprocess
        import sys
        import tempfile
        from pathlib import Path
        with tempfile.TemporaryDirectory() as folder:
            source = str(Path(folder) / "source.sqlite3")
            with patch.dict(os.environ):
                os.environ.pop("DATABASE_URL", None)
                with patch.object(server, "DB", source):
                    token, _ = self.register(1)
                    status, data = self.call("POST", "/v1/posts", self.post_body(), token)
                    self.assertEqual(status, 201)
            command = [sys.executable, "-m", "backend.migrate_sqlite", source, "--confirm-empty-target"]
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            db = server.connect()
            try:
                self.assertEqual(db.execute("SELECT COUNT(*) FROM users").fetchone()[0], 1)
                self.assertTrue(db.execute("SELECT image FROM posts WHERE id=?", (data["post"]["id"],)).fetchone()[0])
                self.assertEqual(db.execute("SELECT COUNT(*) FROM sessions").fetchone()[0], 0)
            finally:
                db.close()
            self.assertNotEqual(subprocess.run(command, capture_output=True).returncode, 0)
