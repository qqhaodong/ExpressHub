from datetime import timedelta

from fastapi import APIRouter, Query
from sqlalchemy import select

from ..db import ENGINE, now, public, tables
from ..deps import Problem, User, result
from ..records import transaction
from ..schemas import Changes, Clear, Records

router = APIRouter()


@router.post("/pickup-records")
def save(body: Records, user: User):
    with transaction(user) as store:
        data = store.push(Changes(pickup_records=body.records))
    ids = data["saved_ids"]["pickup_records"]
    return result({"inserted_or_updated": len(ids), "client_pkg_ids": ids, "reconciled": data["reconciled"]})


@router.get("/pickup-records")
def records(
    user: User,
    days: int = 90,
    limit: int = Query(200, ge=1, le=1000),
    offset: int = Query(0, ge=0, le=1000000),
):
    if days not in (30, 90, 180):
        raise Problem(400, 1001, "保留时长仅支持 30、90、180 天")
    with ENGINE.connect() as conn:
        table = tables(conn).pickup_records
        c = table.c
        query = select(table).where(
            c.owner_id == user.owner, c.deleted == 0, c.picked_at >= now() - timedelta(days=days)
        )
        rows = conn.execute(
            query.order_by(c.picked_at.desc(), c.id.desc()).offset(offset).limit(limit)
        ).mappings()
        return result({"list": [public(row) for row in rows]})


@router.post("/pickup-records/clear")
def clear(body: Clear, user: User):
    if not body.confirm:
        raise Problem(400, 1001, "清空归档需要明确确认")
    with transaction(user) as store:
        count = store.clear(body.through)
    return result({"cleared": count})
