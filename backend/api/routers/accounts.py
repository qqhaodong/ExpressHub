from fastapi import APIRouter
from sqlalchemy import select

from ..db import ENGINE, public, tables
from ..deps import User, result
from ..records import transaction
from ..schemas import Accounts, Changes

router = APIRouter()


@router.post("/accounts/sync")
def sync(body: Accounts, user: User):
    with transaction(user) as store:
        data = store.push(Changes(channel_accounts=body.accounts))
    return result(data)


@router.get("/accounts")
def accounts(user: User, include_deleted: bool = False):
    with ENGINE.connect() as conn:
        table = tables(conn).channel_accounts
        query = select(table).where(table.c.owner_id == user.owner)
        if not include_deleted:
            query = query.where(table.c.deleted == 0)
        rows = conn.execute(query.order_by(table.c.channel, table.c.id)).mappings()
        return result({"list": [public(row) for row in rows]})
