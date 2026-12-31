"""Run only in express-api on a completed disposable simulator exchange.

No endpoint is added. Never remove device registrations or any ordinary owner.
"""

import re

from sqlalchemy import delete, select

from api.db import ENGINE, tables


def cleanup(owner):
    if not re.fullmatch(r"lab-[0-9a-f]{24}", owner):
        raise ValueError("Not an isolated QA owner")
    with ENGINE.begin() as conn:
        db = tables(conn)
        available = {name: table for name, table in vars(db).items() if "owner_id" in table.c}
        grouped = {}
        for name in (
            "user_settings",
            "packages",
            "pickup_records",
            "phone_profiles",
            "sync_logs",
            "channel_accounts",
        ):
            table = available[name]
            rows = conn.execute(select(table).where(table.c.owner_id == owner).with_for_update())
            grouped[name] = rows.mappings().all()
        parcels, phones = grouped["packages"], grouped["phone_profiles"]
        if not (
            len(parcels) == 1
            and parcels[0]["tracking_no"] == "EH" + owner[-12:].upper()
            and parcels[0]["source_type"] == "manual"
            and parcels[0]["title"] == "隔离联调"
            and parcels[0]["pickup_code"] == "QA-0818"
            and parcels[0]["status_category"] == "picked"
            and len(phones) == 1
            and phones[0]["phone_tail"] == "0079"
            and not grouped["pickup_records"]
            and not grouped["channel_accounts"]
            and not grouped["sync_logs"]
            and {s["setting_key"] for s in grouped["user_settings"]} == {"_clock", "picked_cleared_at"}
        ):
            raise ValueError("Unexpected data, no changes made")
        for name in ("phone_profiles", "packages", "user_settings"):
            table = available[name]
            count = conn.execute(delete(table).where(table.c.owner_id == owner)).rowcount
            if count != len(grouped[name]):
                raise ValueError("Concurrent changes, rolling back")
    print("QA owner cleared")
