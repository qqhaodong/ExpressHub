import os
import re
from dataclasses import dataclass

from sqlalchemy.engine import make_url

KEY = re.compile(r"[A-Za-z0-9_.:@-]{1,64}")


@dataclass(frozen=True)
class Settings:
    db_url: str
    api_key: str
    allowed: frozenset[str]
    rate: int

    @classmethod
    def load(cls):
        url = os.environ["DATABASE_URL"]
        key = os.environ["API_SECRET_KEY"]
        allowed = frozenset(k.strip() for k in os.getenv("ALLOWED_OWNER_KEYS", "").split(",") if k.strip())
        if len(key) < 32 or not key.isascii() or not key.isprintable() or key.startswith("ChangeMe"):
            raise ValueError("API_SECRET_KEY must contain at least 32 random ASCII characters")
        parsed = make_url(url)
        if (
            parsed.drivername != "mysql+pymysql"
            or parsed.username in (None, "", "root")
            or not parsed.password
        ):
            raise ValueError("Use a dedicated mysql+pymysql account")
        if any(not KEY.fullmatch(k) for k in allowed):
            raise ValueError("Invalid owner allowlist")
        return cls(url, key, allowed, max(1, int(os.getenv("RATE_PER_SECOND", "10"))))


settings = Settings.load()
