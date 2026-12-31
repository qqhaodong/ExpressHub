from fastapi import APIRouter
from sqlalchemy.dialects.mysql import insert

from ..db import ENGINE, now, tables
from ..deps import Problem, User, result
from ..records import transaction
from ..schemas import Device, Pull, Push

router = APIRouter()


@router.post("/devices/register")
def register(body: Device, user: User):
    if body.device_uuid != user.device:
        raise Problem(400, 1001, "设备标识与请求头不一致")
    with ENGINE.begin() as conn:
        table = tables(conn).devices
        values = body.model_dump()
        values["last_seen_at"] = now()
        statement = insert(table).values(**values)
        conn.execute(
            statement.on_duplicate_key_update(**{k: v for k, v in values.items() if k != "device_uuid"})
        )
    return result({"registered": True, "platform": body.platform})


@router.post("/sync/push")
def push(body: Push, user: User):
    with transaction(user) as store:
        data = store.push(body.changes, body.batch_id)
    return result(data)


@router.post("/sync/pull")
def pull(body: Pull, user: User):
    with transaction(user) as store:
        data = store.pull(body.cursor, body.limit)
    return result(data)
