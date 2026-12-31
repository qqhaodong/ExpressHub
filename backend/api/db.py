"""Reflect the one schema provisioned from docs/database/schema.sql. Never create tables here."""

from datetime import datetime, timedelta, timezone
from threading import Lock
from types import SimpleNamespace

from sqlalchemy import MetaData, create_engine
from sqlalchemy.engine import Connection

from .config import settings

CST = timezone(timedelta(hours=8))
ENGINE = create_engine(
    settings.db_url,
    pool_pre_ping=True,
    pool_recycle=1200,
    pool_size=5,
    max_overflow=5,
    pool_timeout=5,
    hide_parameters=True,
    connect_args={
        "connect_timeout": 4,
        "read_timeout": 8,
        "write_timeout": 8,
        "init_command": "SET time_zone='+08:00'",
    },
)
NAMES = (
    "devices",
    "channel_accounts",
    "packages",
    "pickup_records",
    "phone_profiles",
    "sync_logs",
    "user_settings",
)
_lock = Lock()
_tables = None


def tables(conn: Connection):
    global _tables
    if _tables is None:
        with _lock:
            if _tables is None:
                meta = MetaData()
                meta.reflect(bind=conn, only=NAMES)
                _tables = SimpleNamespace(**meta.tables)
    return _tables


def now() -> datetime:
    return datetime.now(CST).replace(tzinfo=None)


def local_time(value: datetime) -> datetime:
    return value.astimezone(CST).replace(tzinfo=None) if value.tzinfo else value


def iso(value: datetime) -> str:
    return value.replace(tzinfo=CST).isoformat(timespec="microseconds")


def public(row):
    return {
        k: iso(v) if isinstance(v, datetime) else v
        for k, v in row.items()
        if k not in {"owner_id", "id", "client_updated_at", "active_uid"}
    }
