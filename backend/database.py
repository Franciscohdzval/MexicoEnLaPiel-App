"""Small DB-API adapter for SQLite locally and PostgreSQL on managed hosts."""
import os
import sqlite3

IntegrityError = sqlite3.IntegrityError


def using_postgres():
    return os.environ.get("DATABASE_URL", "").startswith(("postgres://", "postgresql://"))


class Row(dict):
    """Support named and positional access, as sqlite3.Row does."""
    def __getitem__(self, key):
        if isinstance(key, int):
            return tuple(self.values())[key]
        return super().__getitem__(key)


class Cursor:
    def __init__(self, cursor):
        self.cursor = cursor

    def _row(self, row):
        if row is None:
            return None
        return Row(zip((column.name for column in self.cursor.description), row))

    def fetchone(self):
        return self._row(self.cursor.fetchone())

    def fetchall(self):
        return [self._row(row) for row in self.cursor.fetchall()]

    def __iter__(self):
        for row in self.cursor:
            yield self._row(row)


class Postgres:
    def __init__(self, connection, driver):
        self.connection = connection
        self.driver = driver

    def execute(self, sql, params=()):
        try:
            return Cursor(self.connection.execute(sql.replace("?", "%s"), params))
        except self.driver.IntegrityError as exc:
            raise IntegrityError(str(exc)) from exc

    def executemany(self, sql, params):
        with self.connection.cursor() as cursor:
            cursor.executemany(sql.replace("?", "%s"), params)

    def executescript(self, sql):
        for statement in sql.split(";"):
            if statement.strip():
                self.execute(statement)

    def commit(self):
        self.connection.commit()

    def close(self):
        self.connection.close()

    def __enter__(self):
        return self

    def __exit__(self, exc_type, exc, traceback):
        if exc_type:
            self.connection.rollback()
        else:
            self.connection.commit()


def open_database(path):
    if using_postgres():
        import psycopg
        return Postgres(psycopg.connect(os.environ["DATABASE_URL"], connect_timeout=10), psycopg)
    if os.environ.get("DATABASE_URL"):
        raise ValueError("DATABASE_URL must be a PostgreSQL URL")
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    db = sqlite3.connect(path, timeout=15)
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA foreign_keys=ON")
    db.execute("PRAGMA journal_mode=WAL")
    return db
