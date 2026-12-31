#!/usr/bin/env python3
"""Read-only evidence for the final phone-to-record-service hop, never a shop client.

Only print counts. A positive result still needs the holder to compare the
official order and the package in the phone app. Unknown or empty is not success.
"""

import argparse
import getpass
import json
import os
import re
import ssl
import sys
from datetime import datetime, timedelta
from http.client import HTTPSConnection
from pathlib import Path
from uuid import uuid4

HOST = os.environ.get("EXPRESS_QA_HOST", "")
CONFIG = Path.home() / ".config/expresshub"
CHANNELS = ("jd", "taobao", "pdd")


class Service:
    def __init__(self, owner):
        if not re.fullmatch(r"[a-zA-Z0-9_.:@-]{1,64}", owner):
            raise ValueError("invalid owner")
        self.context = ssl.create_default_context(cafile=str(CONFIG / "remote.crt"))
        self.leaf = ssl.PEM_cert_to_DER_cert((CONFIG / "server.crt").read_text())
        self.headers = {
            "X-Api-Key": (CONFIG / "api-key").read_text().strip(),
            "X-Device-Id": str(uuid4()),
            "X-Owner-Key": owner,
        }

    def get(self, path):
        conn = HTTPSConnection(HOST, 8443, timeout=15, context=self.context)
        try:
            conn.connect()
            if conn.sock.getpeercert(binary_form=True) != self.leaf:
                raise ValueError("server certificate changed")
            conn.request("GET", "/api/v1/" + path, headers=self.headers)
            response = conn.getresponse()
            if response.status != 200:
                raise ValueError("request failed")
            data = json.loads(response.read())
            if data["code"] != 0:
                raise ValueError("envelope failed")
            return data
        finally:
            conn.close()


def check(service, channel, minutes):
    if channel not in CHANNELS or not 1 <= minutes <= 1440:
        raise ValueError("invalid filter")
    response = service.get("accounts")
    now = datetime.fromisoformat(response["server_time"])
    cutoff = now - timedelta(minutes=minutes)

    def recent(value):
        return value and cutoff <= datetime.fromisoformat(value) <= now + timedelta(seconds=60)

    ids = {
        r["client_account_id"]
        for r in response["data"]["list"]
        if r["channel"] == channel
        and not r["deleted"]
        and r["status"] == "bound"
        and r["platform_uid"]
        and recent(r["last_sync_at"])
        and recent(r["updated_at"])
    }
    if not ids:
        return 0, 0
    items = set()
    for offset in range(0, 3000, 500):
        page = service.get(f"packages?channel={channel}&limit=500&offset={offset}")["data"]
        for row in page["list"]:
            if (
                row["account_client_id"] in ids
                and row["channel"] == channel
                and row["source_type"] == "channel"
                and not row["deleted"]
                and row["status_category"] in {"pending", "transit"}
                and len(row["tracking_no"].strip()) >= 6
                and recent(row["updated_at"])
            ):
                items.add(row["client_pkg_id"])
        if offset + len(page["list"]) >= page["total"]:
            return len(ids), len(items)
        if not page["list"] or not recent(page["list"][-1]["updated_at"]):
            return len(ids), len(items)
    raise ValueError("too many recent records for one verification")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("channel", choices=CHANNELS)
    parser.add_argument("--minutes", type=int, default=30, help="从服务端当前时间回看 1–1440 分钟")
    parser.add_argument("--custom-owner", action="store_true", help="在终端隐式输入自定义同步键")
    args = parser.parse_args()
    if args.custom_owner and not sys.stdin.isatty():
        parser.error("请使用交互终端输入同步键")
    owner = getpass.getpass("同步键（不会回显） ") if args.custom_owner else "default"
    try:
        accounts, packages = check(Service(owner), args.channel, args.minutes)
    except (OSError, ValueError, TypeError, KeyError, IndexError):
        print("无法核实。请检查服务器、证书、密钥、同步键和时间范围。未输出记录详情。", file=sys.stderr)
        return 1
    print(
        f"{args.channel} · 近 {args.minutes} 分钟已同步账号 {accounts} 个，新增或更新的渠道待取/在途包裹 {packages} 件"
    )
    if packages:
        print("记录服务已收到该渠道的近期记录。请在手机本机核对官方运单与应用详情。")
        return 0
    print("未取得本轮入库证据。手动单、历史记录、空列表均不算渠道验收通过。")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
