from datetime import timedelta

from fastapi import APIRouter, Query
from sqlalchemy import and_, func, select

from ..db import ENGINE, now, public, tables
from ..deps import User, result
from ..records import transaction
from ..schemas import Logs

router = APIRouter()


@router.post("/sync-logs/batch")
def batch(body: Logs, user: User):
    with transaction(user) as store:
        count = store.logs(body.logs)
    return result({"saved": count})


@router.get("/sync-logs/failures")
def failures(user: User, hours: int = Query(24, ge=1, le=720)):
    with ENGINE.connect() as conn:
        t = tables(conn)
        logs, accounts = t.sync_logs, t.channel_accounts
        c, a = logs.c, accounts.c
        latest = (
            select(func.max(c.id))
            .where(c.owner_id == user.owner, c.created_at >= now() - timedelta(hours=hours))
            .group_by(c.account_client_id)
        )
        query = select(
            c.account_client_id,
            c.channel,
            a.remark_name,
            c.fail_reason,
            c.fail_message,
            c.created_at.label("last_fail_at"),
        ).select_from(
            logs.outerjoin(
                accounts, and_(a.client_account_id == c.account_client_id, a.owner_id == c.owner_id)
            )
        )
        query = query.where(c.owner_id == user.owner, c.id.in_(latest), c.result_status == "fail").order_by(
            c.id.desc()
        )
        return result({"list": [public(row) for row in conn.execute(query).mappings()]})
