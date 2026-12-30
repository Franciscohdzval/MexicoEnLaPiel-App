"""Initialize the database before starting the API."""
from .server import connect, initialize
from .database import using_postgres

if __name__ == "__main__":
    db = connect()
    try:
        if using_postgres():
            initialize(db)
        print("Database initialized.")
    finally:
        db.close()
