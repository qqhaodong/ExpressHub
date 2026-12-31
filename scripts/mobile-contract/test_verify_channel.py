"""Privacy-safe checks of the read-only acceptance helper, no live records."""

from datetime import datetime, timedelta
from unittest import TestCase

from verify_channel import check

NOW = datetime.fromisoformat("2026-12-30T10:00:00+00:00")
FRESH = NOW.isoformat()
OLD = (NOW - timedelta(hours=5)).isoformat()


class Service:
    def __init__(self):
        self.account = {
            "client_account_id": "account",
            "channel": "jd",
            "deleted": 0,
            "status": "bound",
            "platform_uid": "uid",
            "last_sync_at": FRESH,
            "updated_at": FRESH,
        }
        self.row = {
            "client_pkg_id": "one",
            "tracking_no": "JD000001",
            "deleted": 0,
            "source_type": "channel",
            "channel": "jd",
            "account_client_id": "account",
            "status_category": "pending",
            "updated_at": FRESH,
        }
        self.rows = []

    def get(self, path):
        if path == "accounts":
            return {"server_time": FRESH, "data": {"list": [self.account]}}
        assert path.startswith("packages?channel=jd&")
        offset = int(path.split("offset=")[-1])
        return {
            "data": {"list": self.rows[offset : offset + 500], "total": len(self.rows)}
        }


class ReceiptTest(TestCase):
    def test_empty_and_manual_are_never_evidence(self):
        service = Service()
        self.assertEqual(check(service, "jd", 30), (1, 0))
        for change in (
            {"source_type": "manual"},
            {"status_category": "picked"},
            {"updated_at": OLD},
            {"account_client_id": "other"},
            {"channel": "pdd"},
            {"deleted": 1},
            {"tracking_no": ""},
        ):
            service.rows = [{**service.row, **change}]
            self.assertEqual(check(service, "jd", 30), (1, 0))

    def test_account_must_be_bound_recent_and_identified(self):
        for change in (
            {"last_sync_at": None},
            {"platform_uid": ""},
            {"updated_at": OLD},
            {"status": "expired"},
            {"deleted": 1},
            {"channel": "1688"},
        ):
            service = Service()
            service.account.update(change)
            service.rows = [service.row]
            self.assertEqual(check(service, "jd", 30), (0, 0))

    def test_repeated_row_and_multiple_pages(self):
        service = Service()
        service.rows = [service.row] * 500 + [
            dict(service.row, client_pkg_id="two", status_category="transit")
        ]
        self.assertEqual(check(service, "jd", 30), (1, 2))
