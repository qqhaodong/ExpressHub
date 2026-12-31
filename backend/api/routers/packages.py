from typing import Literal

from fastapi import APIRouter, Query
from sqlalchemy import func, or_, select

from ..db import ENGINE, public, tables
from ..deps import User, result
from ..schemas import Category, Channel

router = APIRouter()


@router.get("/packages")
def packages(
    user: User,
    status_category: Category | None = None,
    phone_tail: str | None = Query(None, pattern=r"^[0-9]{4}$"),
    channel: Channel | Literal["manual"] | None = None,
    keyword: str = Query("", max_length=64),
    limit: int = Query(100, ge=1, le=500),
    offset: int = Query(0, ge=0, le=1000000),
):
    with ENGINE.connect() as conn:
        table = tables(conn).packages
        c = table.c
        filters = [c.owner_id == user.owner, c.deleted == 0]
        for column, value in (
            (c.status_category, status_category),
            (c.phone_tail, phone_tail),
            (c.channel, channel),
        ):
            if value:
                filters.append(column == value)
        if keyword.strip():
            filters.append(
                or_(
                    *(
                        col.contains(keyword.strip(), autoescape=True)
                        for col in (c.tracking_no, c.title, c.location_name, c.pickup_code)
                    )
                )
            )
        total = conn.scalar(select(func.count()).select_from(table).where(*filters))
        query = (
            select(table)
            .where(*filters)
            .order_by(c.updated_at.desc(), c.id.desc())
            .offset(offset)
            .limit(limit)
        )
        return result({"list": [public(r) for r in conn.execute(query).mappings()], "total": total})


@router.get("/stats/summary")
def summary(user: User):
    with ENGINE.begin() as conn:
        t = tables(conn)

        def counts(table, key):
            return dict(
                conn.execute(
                    select(key, func.count())
                    .where(table.c.owner_id == user.owner, table.c.deleted == 0)
                    .group_by(key)
                ).all()
            )

        packages = counts(t.packages, t.packages.c.status_category)
        accounts = counts(t.channel_accounts, t.channel_accounts.c.status)
        picked = conn.scalar(
            select(func.count())
            .select_from(t.pickup_records)
            .where(t.pickup_records.c.owner_id == user.owner, t.pickup_records.c.deleted == 0)
        )
    return result(
        {
            "pending_count": packages.get("pending", 0),
            "transit_count": packages.get("transit", 0),
            "picked_count": picked,
            "account_total": sum(accounts.values()),
            "account_normal": accounts.get("bound", 0),
            "account_expired": accounts.get("expired", 0),
        }
    )
