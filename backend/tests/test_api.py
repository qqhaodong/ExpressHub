"""Exercise the actual ASGI app against the real, fresh MySQL schema and restricted account."""

import json
import os
import re
import uuid
from concurrent.futures import ThreadPoolExecutor
from datetime import timedelta
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import inspect, select, text

from api import main, maintenance
from api.config import settings
from api.db import ENGINE, iso, now, tables
from api.deps import Limiter

ROOT = "/api/v1"


@pytest.fixture(scope="session", autouse=True)
def test_environment():
    if os.environ.get("EXPRESS_TEST_DB") != "isolated":
        pytest.fail("Use ./test.sh for an isolated database")
    with TestClient(main.app) as client:
        yield client


@pytest.fixture
def client(test_environment):
    return test_environment


@pytest.fixture
def headers():
    return {
        "X-Api-Key": settings.api_key,
        "X-Device-Id": str(uuid.uuid4()),
        "X-Owner-Key": f"test-{uuid.uuid4()}",
    }


def post(client, headers, path, body):
    response = client.post(ROOT + path, headers=headers, json=body)
    assert response.status_code == 200, response.text
    msg = response.json()
    assert msg["code"] == 0
    assert set(msg) == {"code", "msg", "data", "server_time"}
    return msg["data"]


def push(client, headers, **changes):
    return post(client, headers, "/sync/push", {"changes": changes, "batch_id": "retry-key"})


def pull(client, headers, **args):
    return post(client, headers, "/sync/pull", args)


def get(client, headers, path):
    response = client.get(ROOT + path, headers=headers)
    assert response.status_code == 200, response.text
    return response.json()["data"]


def test_documented_roundtrip(client, headers):
    """Execute the checked-in Markdown directly. Never send examples to a live API."""
    document = (Path(__file__).parents[1] / "api-contract" / "02-API接口设计文档.md").read_text()
    blocks = [json.loads(raw) for raw in re.findall(r"```json\s*(.*?)\s*```", document, re.S)]

    def example(field):
        [body] = [item for item in blocks if field in item]
        return body

    device = example("device_uuid")
    headers["X-Device-Id"] = device["device_uuid"]
    assert post(client, headers, "/devices/register", device)["registered"]
    batch = example("changes")
    [expected] = [item["data"] for item in blocks if "saved_counts" in item.get("data", {})]
    for _ in range(2):
        actual = post(client, headers, "/sync/push", batch)
        assert actual["saved_counts"] == expected["saved_counts"]
        assert actual["saved_ids"] == expected["saved_ids"]
        assert actual["account_aliases"] == actual["reconciled"] == {}
    snapshot = post(client, headers, "/sync/pull", example("cursor"))
    for group, size in expected["saved_counts"].items():
        assert len(snapshot[group]) == size
    assert not snapshot["has_more"]
    assert not pull(client, headers, cursor=snapshot["next_cursor"])["packages"]
    assert post(client, headers, "/sync-logs/batch", example("logs"))["saved"] == 2
    assert len(get(client, headers, "/sync-logs/failures")["list"]) == 1
    assert post(client, headers, "/pickup-records/clear", example("confirm"))["cleared"] == 1
    remaining = pull(client, headers)
    assert not remaining["pickup_records"]
    assert remaining["packages"] == snapshot["packages"]


def acct(key, **fields):
    return {"client_account_id": str(key), "channel": "jd", "platform_uid": f"user-{key}", **fields}


def pkg(key="P", **fields):
    return {
        "client_pkg_id": str(key),
        "tracking_no": f"SF00001{key}",
        "title": "测试🍊",
        "phone_tail": "0007",
        "channel": "manual",
        "status_category": "pending",
        "pickup_code": "A-38",
        "code_source": "manual",
        **fields,
    }


def pickup(key="P", **fields):
    return {
        "client_pkg_id": str(key),
        "picked_at": iso(now() - timedelta(minutes=10)),
        "picked_source": "manual",
        "time_source": "device",
        **fields,
    }


def test_schema_and_health(client, headers):
    with ENGINE.connect() as conn:
        assert len(inspect(conn).get_table_names()) == 7
        grants = ";".join(conn.scalars(text("SHOW GRANTS")))
        assert "ALL PRIVILEGES" not in grants and "DROP" not in grants
        assert "SELECT, INSERT, UPDATE, DELETE" in grants
        assert not any("cookie" in c.name for t in vars(tables(conn)).values() for c in t.columns)
    assert client.get(ROOT + "/health").json()["data"]["db"] == "ok"
    paths = client.get("/openapi.json", headers=headers).json()["paths"]
    assert sum(len(methods) for methods in paths.values()) == 13
    assert client.get("/docs", headers=headers).status_code == 200
    for path, methods in paths.items():
        if path.endswith("/health"):
            continue
        for method in methods:
            assert client.request(method, path).status_code == 401


@pytest.mark.parametrize("key", ["X-Api-Key", "X-Device-Id", "X-Owner-Key", "bad-key"])
def test_auth(client, headers, key):
    if key == "bad-key":
        headers["X-Api-Key"] = "wrong"
    else:
        del headers[key]
    resp = client.post(ROOT + "/sync/push", headers=headers, json={})
    assert resp.status_code == 401 and resp.json()["code"] == 1002


def test_allowlist_and_limit(client, headers, monkeypatch):
    monkeypatch.setattr(main, "limiter", Limiter(1))
    assert client.get(ROOT + "/accounts", headers=headers).status_code == 200
    resp = client.get(ROOT + "/accounts", headers=headers)
    assert (resp.status_code, resp.json()["code"], resp.headers["Retry-After"]) == (429, 1029, "1")
    monkeypatch.setattr(main, "limiter", Limiter(1000))
    from dataclasses import replace

    from api import deps

    monkeypatch.setattr(deps, "settings", replace(settings, allowed=frozenset({"other"})))
    assert client.get(ROOT + "/accounts", headers=headers).status_code == 403


def test_registration(client, headers):
    body = {"device_uuid": headers["X-Device-Id"], "platform": "ios"}
    for _ in range(2):
        assert post(client, headers, "/devices/register", body)["registered"]
    with ENGINE.connect() as conn:
        t = tables(conn).devices
        assert len(conn.execute(select(t).where(t.c.device_uuid == body["device_uuid"])).all()) == 1
    bad = client.post(ROOT + "/devices/register", headers=headers, json={**body, "device_uuid": "other"})
    assert bad.status_code == 400


def test_limit_and_atomic_rollback(client, headers):
    post(client, headers, "/accounts/sync", {"accounts": [acct(1), acct(2, status="expired"), acct(3)]})
    failed = client.post(
        ROOT + "/sync/push",
        headers=headers,
        json={"changes": {"channel_accounts": [acct(4, channel="pdd"), acct(5)], "packages": [pkg()]}},
    )
    assert failed.status_code == 403 and failed.json()["code"] == 1003
    assert len(get(client, headers, "/accounts")["list"]) == 3
    assert get(client, headers, "/packages")["total"] == 0
    result = push(client, headers, channel_accounts=[acct("alias", platform_uid="user-1")])
    assert result["account_aliases"] == {"alias": "1"}
    push(client, headers, channel_accounts=[acct(4), acct(1, deleted=1)])
    assert len(get(client, headers, "/accounts?include_deleted=true")["list"]) == 4
    assert get(client, headers, "/stats/summary")["account_expired"] == 1


def test_quota_conflict_only_blocks_the_rejected_id(client, headers):
    # Both phones saw one free slot offline. The loser must be able to upload
    # other accounts, manual records and their logs without losing its pending edit.
    push(client, headers, channel_accounts=[acct(1), acct(2), acct(3)])
    batch = [acct(1, remark_name="保留"), acct("a", channel="pdd"), acct("new")]
    failure = client.post(
        ROOT + "/sync/push",
        headers=headers,
        json={"changes": {"channel_accounts": batch, "packages": [pkg()]}},
    )
    assert failure.status_code == 403
    assert failure.json()["data"] == {"channel": "jd", "client_account_id": "new"}
    assert get(client, headers, "/packages")["total"] == 0
    saved = push(client, headers, channel_accounts=batch[:2], packages=[pkg()])
    assert saved["saved_ids"]["channel_accounts"] == ["1", "a"]
    push(client, headers, channel_accounts=[batch[2], acct(2, deleted=1)])
    peers = get(client, headers, "/accounts")["list"]
    assert {r["client_account_id"] for r in peers} == {"1", "3", "new", "a"}
    assert get(client, headers, "/packages")["total"] == 1


def test_concurrent_new_owner_never_gets_four_accounts(client, headers):
    def bind(i):
        return client.post(ROOT + "/accounts/sync", headers=headers, json={"accounts": [acct(i)]}).status_code

    with ThreadPoolExecutor(max_workers=10) as pool:
        codes = list(pool.map(bind, range(10)))
    assert sorted(codes) == [200] * 3 + [403] * 7
    assert len(get(client, headers, "/accounts")["list"]) == 3


def test_concurrent_uid_race(client, headers):
    def bind(i):
        return push(client, headers, channel_accounts=[acct(i, platform_uid="same")])

    with ThreadPoolExecutor(max_workers=5) as pool:
        results = list(pool.map(bind, range(5)))
    assert sum(len(r["account_aliases"]) for r in results) == 4
    assert len(get(client, headers, "/accounts")["list"]) == 1


def test_idempotent_push_earliest_pickup_and_snapshot(client, headers):
    body = dict(
        channel_accounts=[acct(1)],
        packages=[pkg()],
        pickup_records=[pickup()],
        phone_profiles=[{"phone_tail": "0007", "remark": "家人"}],
        user_settings=[{"setting_key": "group_rule", "setting_value": "flat"}],
        sync_logs=[{"account_client_id": "1", "channel": "jd", "result_status": "ok"}],
    )
    first = push(client, headers, **body)
    assert push(client, headers, **body)["next_cursor"] == first["next_cursor"]
    assert pull(client, headers, cursor=first["next_cursor"])["packages"] == []
    earliest = iso(now() - timedelta(hours=2))
    post(
        client,
        headers,
        "/pickup-records",
        {"records": [pickup(picked_at=earliest, picked_source="auto", time_source="platform")]},
    )
    post(client, headers, "/pickup-records", {"records": [pickup(account_remark="家人")]})
    rows = get(client, headers, "/pickup-records?days=30")["list"]
    assert len(rows) == 1 and rows[0]["picked_at"] == earliest
    assert rows[0]["picked_source"] == "auto" and rows[0]["account_remark"] == "家人"
    with ENGINE.connect() as conn:
        for name, table in vars(tables(conn)).items():
            if name == "devices":
                continue
            stmt = select(table).where(table.c.owner_id == headers["X-Owner-Key"])
            if name == "user_settings":
                stmt = stmt.where(table.c.setting_key != "_clock")
            assert len(conn.execute(stmt).all()) == 1, name


def test_clear_and_undo(client, headers):
    other = {**headers, "X-Owner-Key": headers["X-Owner-Key"].upper()}
    picked = pickup()
    push(
        client,
        headers,
        packages=[pkg(), pkg("Q", status_category="transit", pickup_code="")],
        pickup_records=[picked],
    )
    push(client, other, pickup_records=[picked])
    cursor = pull(client, headers)["next_cursor"]
    push(client, headers, pickup_records=[{**picked, "deleted": 1, "updated_at": iso(now())}])
    assert pull(client, headers, cursor=cursor)["pickup_records"][0]["deleted"] == 1
    assert get(client, headers, "/stats/summary")["picked_count"] == 0
    push(client, headers, pickup_records=[pickup(updated_at=iso(now()))])
    for flag in [False, 1, "true"]:
        assert (
            client.post(ROOT + "/pickup-records/clear", headers=headers, json={"confirm": flag}).status_code
            == 400
        )
    assert post(client, headers, "/pickup-records/clear", {"confirm": True})["cleared"] == 1
    assert get(client, headers, "/packages")["total"] == 2
    assert get(client, headers, "/pickup-records")["list"] == []
    assert len(get(client, other, "/pickup-records")["list"]) == 1
    changes = pull(client, headers, cursor=cursor)
    assert changes["user_settings"][0]["setting_key"] == "picked_cleared_at"
    push(client, headers, pickup_records=[picked])
    assert get(client, headers, "/pickup-records")["list"] == []


def test_global_cursor_pagination_and_tombstone(client, headers, monkeypatch):
    from api import records

    instant = now()
    monkeypatch.setattr(records, "now", lambda: instant)
    push(
        client,
        headers,
        channel_accounts=[acct(1), acct(2)],
        packages=[pkg(i) for i in range(25)],
        pickup_records=[pickup(i) for i in range(7)],
        phone_profiles=[{"phone_tail": "8888"}],
        user_settings=[{"setting_key": "keep_days", "setting_value": "180"}],
    )
    cursor = None
    stamps = []
    for _ in range(30):
        response = pull(client, headers, cursor=cursor, limit=3)
        page = [r["updated_at"] for name in records.KEYS for r in response[name]]
        assert 0 < len(page) <= 3
        stamps += sorted(page)
        cursor = response["next_cursor"]
        if not response["has_more"]:
            break
    assert len(stamps) == 36 and stamps == sorted(set(stamps))
    assert pull(client, headers, cursor=cursor)["next_cursor"] == cursor
    push(client, headers, packages=[pkg(0, deleted=1)], channel_accounts=[acct(1, deleted=1)])
    page = pull(client, headers, cursor=cursor)
    assert page["packages"][0]["deleted"] == page["channel_accounts"][0]["deleted"] == 1
    assert get(client, headers, "/packages")["total"] == 24
    for bad in ("bad-cursor", iso(now() + timedelta(days=1))):
        resp = client.post(ROOT + "/sync/pull", headers=headers, json={"cursor": bad})
        assert resp.status_code == 409 and resp.json()["code"] == 2002


def test_old_push_and_newer_phone_remark(client, headers):
    push(
        client,
        headers,
        packages=[pkg(updated_at=iso(now()))],
        phone_profiles=[{"phone_tail": "0007", "remark": "爱人", "hidden": 1}],
    )
    response = push(
        client,
        headers,
        packages=[pkg(title="older", updated_at=iso(now() - timedelta(days=5)))],
        phone_profiles=[{"phone_tail": "0007", "remark": ""}],
    )
    assert response["reconciled"]["packages"][0]["title"] == "测试🍊"
    result = pull(client, headers)
    assert result["phone_profiles"][0]["remark"] == "爱人" and result["phone_profiles"][0]["hidden"] == 1
    assert get(client, headers, "/packages?keyword=测试&phone_tail=0007&channel=manual")["total"] == 1
    assert get(client, headers, "/packages?keyword=%25")["total"] == 0


@pytest.mark.parametrize(
    "changes",
    [
        {"channel_accounts": [acct(1, cookie="private-secret")]},
        {"packages": [pkg(phone_mask="13712345566")]},
        {"packages": [pkg(phone_tail="13712345566")]},
        {"packages": [pkg(title="pt_key=private-secret")]},
        {"packages": [pkg(owner_id="other")]},
        {"packages": [pkg(pickup_code="x" * 21)]},
        {"packages": [pkg(pickup_code="")]},
        {"user_settings": [{"setting_key": "api_key", "setting_value": "private-secret"}]},
        {"phone_profiles": [{"phone_tail": "55555"}]},
    ],
)
def test_privacy_validation(client, headers, changes):
    response = client.post(ROOT + "/sync/push", headers=headers, json={"changes": changes})
    assert response.status_code == 400 and response.json()["code"] == 1001
    assert "private-secret" not in response.text


def test_replaced_account_is_removed_on_late_device_even_when_full(client, headers):
    push(client, headers, channel_accounts=[acct(1), acct(2), acct(3)])
    push(client, headers, channel_accounts=[acct(1, deleted=1), acct(4)])
    late = push(client, headers, channel_accounts=[acct(1, status="expired")])
    assert late["saved_ids"]["channel_accounts"] == ["1"]
    assert late["reconciled"]["channel_accounts"][0]["deleted"] == 1
    assert len(get(client, headers, "/accounts")["list"]) == 3
    # A later explicit binding for that platform ID is a different local session.
    push(client, headers, channel_accounts=[acct(4, deleted=1), acct("again", platform_uid="user-1")])
    late = push(client, headers, channel_accounts=[acct(1)])
    assert late["reconciled"]["channel_accounts"][0]["deleted"] == 1
    assert not late["account_aliases"]


def test_alias_rewrites_package_and_failure_log_in_one_push(client, headers):
    push(client, headers, channel_accounts=[acct("original", remark_name="原账号")])
    log = {"account_client_id": "alias", "channel": "jd", "result_status": "fail", "fail_reason": "timeout"}
    body = {
        "channel_accounts": [acct("alias", platform_uid="user-original")],
        "packages": [pkg(source_type="channel", channel="jd", account_client_id="alias")],
        "sync_logs": [log],
    }
    for _ in range(2):
        assert push(client, headers, **body)["account_aliases"] == {"alias": "original"}
    assert get(client, headers, "/packages")["list"][0]["account_client_id"] == "original"
    failures = get(client, headers, "/sync-logs/failures")["list"]
    assert len(failures) == 1
    assert failures[0]["account_client_id"] == "original" and failures[0]["remark_name"] == "原账号"
    ok = {**log, "account_client_id": "original", "result_status": "ok", "fail_reason": ""}
    post(client, headers, "/sync-logs/batch", {"logs": [ok]})
    assert get(client, headers, "/sync-logs/failures")["list"] == []


def test_last_log_only(client, headers):
    push(client, headers, channel_accounts=[acct(1, remark_name="小号")])
    log = {"account_client_id": "1", "channel": "jd", "result_status": "fail", "fail_reason": "timeout"}
    post(client, headers, "/sync-logs/batch", {"logs": [log]})
    assert get(client, headers, "/sync-logs/failures")["list"][0]["remark_name"] == "小号"
    post(client, headers, "/sync-logs/batch", {"logs": [{**log, "result_status": "ok", "fail_reason": ""}]})
    assert get(client, headers, "/sync-logs/failures")["list"] == []


def test_retention(client, headers):
    push(
        client,
        headers,
        user_settings=[{"setting_key": "keep_days", "setting_value": "30"}],
        pickup_records=[pickup("old", picked_at=iso(now() - timedelta(days=31))), pickup("stay")],
    )
    maintenance.cleanup()
    assert [r["client_pkg_id"] for r in get(client, headers, "/pickup-records?days=180")["list"]] == ["stay"]


def test_database_failure_is_redacted(client, monkeypatch):
    from sqlalchemy.exc import OperationalError

    def stop():
        raise OperationalError("private", {}, Exception("private-secret"))

    monkeypatch.setattr(ENGINE, "connect", stop)
    resp = client.get(ROOT + "/health")
    assert (resp.status_code, resp.json()["code"], resp.json()["data"]["db"]) == (503, 5001, "error")
    assert "private" not in resp.text


def test_manual_transit_undo_uses_matching_tombstone(client, headers):
    p = pkg(pickup_code="", code_source="none")
    undo = pickup(deleted=1, channel="manual", tracking_no=p["tracking_no"])
    for changed in ({"client_pkg_id": "else"}, {"tracking_no": "OTHER99"}, {"deleted": 0}):
        data = {"changes": {"packages": [p], "pickup_records": [{**undo, **changed}]}}
        assert client.post(ROOT + "/sync/push", headers=headers, json=data).status_code == 400
    push(client, headers, packages=[p], pickup_records=[undo])
    push(client, headers, packages=[{**p, "phone_tail": "0110"}])
    assert pull(client, headers)["packages"][0]["status_category"] == "pending"
    assert get(client, headers, "/pickup-records")["list"] == []
    push(client, headers, packages=[pkg()])
    assert pull(client, headers)["packages"][0]["pickup_code"] == "A-38"


def test_platform_refresh_never_replaces_a_manual_code(client, headers):
    p = pkg(source_type="channel", channel="jd", account_client_id="a")
    push(client, headers, channel_accounts=[acct("a")], packages=[p])
    push(client, headers, packages=[{**p, "pickup_code": "other", "code_source": "platform"}])
    row = pull(client, headers)["packages"][0]
    assert row["pickup_code"] == "A-38" and row["code_source"] == "manual"


def test_empty_remark_keeps_label_but_unhide_succeeds(client, headers):
    phone = {"phone_tail": "0100", "source": "manual"}
    push(client, headers, phone_profiles=[dict(phone, remark="家人", hidden=1)])
    push(client, headers, phone_profiles=[dict(phone, remark="")])
    entry = pull(client, headers)["phone_profiles"][0]
    assert entry["remark"] == "家人" and entry["hidden"] == 1
    push(client, headers, phone_profiles=[dict(phone, hidden=0)])
    entry = pull(client, headers)["phone_profiles"][0]
    assert entry["remark"] == "家人" and entry["hidden"] == 0
    push(client, headers, phone_profiles=[dict(phone, remark="亲人")])
    assert pull(client, headers)["phone_profiles"][0]["remark"] == "亲人"


def test_rediscovery_preserves_hidden_and_returns_correction(client, headers):
    custom = {"phone_tail": "0102", "remark": "爸爸", "hidden": 1, "source": "manual"}
    push(client, headers, phone_profiles=[custom])
    cursor = pull(client, headers)["next_cursor"]
    other = {**headers, "X-Device-Id": str(uuid.uuid4())}
    change = {"phone_tail": "0102", "remark": "", "hidden": 0, "source": "auto"}
    result = push(client, other, phone_profiles=[change])
    assert result["saved_ids"]["phone_profiles"] == ["0102"]
    corrected = result["reconciled"]["phone_profiles"][0]
    assert all(corrected[k] == v for k, v in custom.items())
    assert pull(client, headers, cursor=cursor)["phone_profiles"] == []


def test_late_active_snapshot_cannot_undo_pickup_or_restore_cleared(client, headers):
    active = pkg()
    closed = pkg(status_category="picked")
    archive = pickup(tracking_no=closed["tracking_no"], channel="manual")
    push(client, headers, packages=[closed], pickup_records=[archive])
    other = {**headers, "X-Device-Id": str(uuid.uuid4())}
    result = push(client, other, packages=[dict(active, updated_at=iso(now()))])
    assert result["reconciled"]["packages"][0]["status_category"] == "picked"
    assert get(client, headers, "/stats/summary")["pending_count"] == 0
    push(client, headers, packages=[active], pickup_records=[dict(archive, deleted=1, updated_at=iso(now()))])
    assert get(client, headers, "/stats/summary")["pending_count"] == 1
    push(client, headers, packages=[closed], pickup_records=[dict(archive, updated_at=iso(now()))])
    post(client, headers, "/pickup-records/clear", {"confirm": True})
    push(client, other, packages=[active])
    counts = get(client, headers, "/stats/summary")
    assert counts["pending_count"] == counts["picked_count"] == 0


def test_late_undo_after_clear_cannot_reopen_picked_package(client, headers):
    closed = pkg(status_category="picked")
    archive = pickup(tracking_no=closed["tracking_no"], channel="manual")
    push(client, headers, packages=[closed], pickup_records=[archive])
    post(client, headers, "/pickup-records/clear", {"confirm": True})
    offline = {**headers, "X-Device-Id": str(uuid.uuid4())}
    result = push(
        client,
        offline,
        packages=[pkg(updated_at=iso(now()))],
        pickup_records=[dict(archive, deleted=1, updated_at=iso(now()))],
    )
    assert result["reconciled"]["user_settings"][0]["setting_key"] == "picked_cleared_at"
    assert result["reconciled"]["packages"][0]["status_category"] == "picked"
    snapshot = pull(client, headers)
    assert snapshot["packages"][0]["status_category"] == "picked"
    assert not snapshot["pickup_records"]
    assert get(client, headers, "/stats/summary")["pending_count"] == 0


@pytest.mark.parametrize("old_deleted", [0, 1])
def test_older_pickup_transition_and_fresher_snapshot_stay_atomic(client, headers, old_deleted):
    """An edited package timestamp can't override the newer pickup/undo operation."""
    category = "pending" if old_deleted else "picked"
    first = pkg(status_category=category)
    archive = pickup(
        tracking_no=first["tracking_no"], channel="manual", updated_at=iso(now()), deleted=old_deleted
    )
    push(client, headers, packages=[first], pickup_records=[archive])
    second = pkg(status_category="picked" if old_deleted else "pending", updated_at=iso(now()))
    offline = {**headers, "X-Device-Id": str(uuid.uuid4())}
    result = push(
        client,
        offline,
        packages=[second],
        pickup_records=[
            dict(archive, deleted=1 - old_deleted, updated_at=iso(now() - timedelta(seconds=60)))
        ],
    )
    assert result["reconciled"]["packages"][0]["status_category"] == category
    assert result["reconciled"]["pickup_records"][0]["deleted"] == old_deleted
    assert result["saved_ids"]["packages"] == result["saved_ids"]["pickup_records"] == ["P"]
    data = pull(client, headers)
    assert data["packages"][0]["status_category"] == category
    assert data["pickup_records"][0]["deleted"] == old_deleted


def test_older_pending_package_cannot_partially_undo_archive(client, headers):
    first = pkg(status_category="picked", updated_at=iso(now()))
    archive = pickup(tracking_no=first["tracking_no"], channel="manual", updated_at=iso(now()))
    push(client, headers, packages=[first], pickup_records=[archive])
    second = pkg(updated_at=iso(now() - timedelta(minutes=1)))
    result = push(
        client, headers, packages=[second], pickup_records=[dict(archive, deleted=1, updated_at=iso(now()))]
    )
    assert result["reconciled"]["packages"][0]["status_category"] == "picked"
    assert result["reconciled"]["pickup_records"][0]["deleted"] == 0
    assert get(client, headers, "/stats/summary")["picked_count"] == 1


def test_batch_push_and_query_latency(client, headers):
    """Real ASGI requests to the isolated Docker MySQL, excluding Internet transport."""
    from time import perf_counter

    timings = {"push": [], "query": []}
    for iteration in range(65):
        items = [pkg(i + 25 * (iteration % 20), title=f"更新 {iteration}") for i in range(25)]
        start = perf_counter()
        result = push(client, headers, packages=items)
        after_write = perf_counter()
        data = get(client, headers, "/packages?status_category=pending&limit=25")
        end = perf_counter()
        assert result["saved_counts"]["packages"] == len(data["list"]) == 25
        if iteration >= 5:
            timings["push"].append((after_write - start) * 1000)
            timings["query"].append((end - after_write) * 1000)
    assert data["total"] == 500
    for name, values in timings.items():
        values.sort()
        print(f"ASGI + MySQL {name}: n=60 p50={values[29]:.2f} p95={values[56]:.2f} max={values[-1]:.2f} ms")

@pytest.mark.parametrize("channel", ["douyin", "1688"])
def test_retired_channels_reject_new_account_transaction(client, headers, channel):
    change = {"channel_accounts": [acct("allowed"), acct("retired", channel=channel)]}
    response = client.post(ROOT + "/sync/push", headers=headers, json={"changes": change})
    assert response.status_code == 400
    assert response.json()["code"] == 1001
    assert not pull(client, headers)["channel_accounts"]


@pytest.mark.parametrize("shop", ["抖音商城", "1688", "小红书", "京东", "拼多多", "淘宝"])
def test_manual_marketplace_is_not_a_login(client, headers, shop):
    for _ in range(2):
        push(client, headers, packages=[pkg(shop=shop, source_type="manual", account_client_id="manual")])
    snapshot = pull(client, headers)
    assert not snapshot["channel_accounts"]
    [item] = snapshot["packages"]
    assert item["shop"] == shop
    assert item["channel"] == item["account_client_id"] == item["source_type"] == "manual"
