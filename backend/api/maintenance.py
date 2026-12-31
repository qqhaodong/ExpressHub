"""Daily retention with the same owner lock and clear marker as the API."""

import asyncio
import logging
from datetime import timedelta

from sqlalchemy import delete, select

from .db import ENGINE, now, tables
from .deps import Identity
from .records import transaction


def cleanup():
    with ENGINE.begin() as conn:
        t = tables(conn)
        conn.execute(delete(t.sync_logs).where(t.sync_logs.c.created_at < now() - timedelta(days=30)))
        owners = list(conn.scalars(select(t.pickup_records.c.owner_id).distinct()))
    for owner in owners:
        with transaction(Identity(owner, "retention")) as store:
            prefs = store.current("user_settings", ["keep_days"])
            days = int(prefs.get("keep_days", {}).get("setting_value", 90))
            store.clear(now() - timedelta(days=days))


async def run():
    while True:
        current = now()
        scheduled = current.replace(hour=3, minute=20, second=0, microsecond=0)
        if scheduled <= current:
            scheduled += timedelta(days=1)
        await asyncio.sleep((scheduled - current).total_seconds())
        try:
            await asyncio.to_thread(cleanup)
        except Exception as exc:
            logging.error("Retention failed (%s)", type(exc).__name__)
