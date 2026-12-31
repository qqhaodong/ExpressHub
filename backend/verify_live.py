"""Read-only production smoke test. Never send a key to the cleartext listener."""

import json
import os
import ssl
from http.client import HTTPConnection, HTTPSConnection
from pathlib import Path
from uuid import uuid4

HOST = os.environ.get("EXPRESS_QA_HOST", "127.0.0.1")
CONFIG = Path.home() / ".config/expresshub"


def check(conn, path, headers, expected):
    conn.request("GET", "/api/v1/" + path, headers=headers)
    response = conn.getresponse()
    obj = json.loads(response.read())
    if response.status != expected or obj["code"] != {200: 0, 401: 1002}[expected]:
        raise RuntimeError(f"{path} failed: HTTP {response.status}, code {obj['code']}")
    print(path, response.status, obj["code"], obj["data"].get("db", ""))
    conn.close()


def main():
    context = ssl.create_default_context(cafile=str(CONFIG / "remote.crt"))
    check(HTTPConnection(HOST, 8080, timeout=12), "health", {}, 200)
    for path, auth, status in (
        ("health", False, 200),
        ("accounts", False, 401),
        ("stats/summary", True, 200),
    ):
        conn = HTTPSConnection(HOST, 8443, context=context, timeout=12)
        conn.connect()
        if conn.sock.getpeercert(binary_form=True) != ssl.PEM_cert_to_DER_cert(
            (CONFIG / "server.crt").read_text()
        ):
            raise RuntimeError("Unexpected leaf certificate")
        headers = {"X-Device-Id": str(uuid4()), "X-Owner-Key": "default"}
        if auth:
            headers["X-Api-Key"] = (CONFIG / "api-key").read_text().strip()
        check(conn, path, headers, status)


if __name__ == "__main__":
    main()
