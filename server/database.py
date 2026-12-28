import os
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker

try:
    from dotenv import load_dotenv
except ImportError:  # pragma: no cover - optional fallback when env vars are injected externally
    def load_dotenv(*args, **kwargs):
        return False

load_dotenv()

DATABASE_URL = os.environ.get(
    "DATABASE_URL",
    "postgresql+psycopg2://postgres:123456a%40@localhost:5432/econnectdb",
)

def _env_int(name: str, default: int) -> int:
    raw_value = (os.environ.get(name, "") or "").strip()
    try:
        return int(raw_value) if raw_value else default
    except ValueError:
        return default


# Every Cloud Run instance opens up to DB_POOL_SIZE + DB_MAX_OVERFLOW connections.
# Keep (max instances x that sum) below the Cloud SQL max_connections limit.
engine = create_engine(
    DATABASE_URL,
    pool_pre_ping=True,
    pool_size=_env_int("DB_POOL_SIZE", 5),
    max_overflow=_env_int("DB_MAX_OVERFLOW", 10),
    pool_timeout=_env_int("DB_POOL_TIMEOUT_SECONDS", 30),
    pool_recycle=_env_int("DB_POOL_RECYCLE_SECONDS", 1800),
)
SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()
