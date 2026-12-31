import hmac
import time
from collections import OrderedDict, deque
from dataclasses import dataclass
from threading import Lock
from typing import Annotated

from fastapi import Depends, Request
from fastapi.responses import JSONResponse
from fastapi.security import APIKeyHeader

from .config import KEY, settings
from .db import iso, now


class Problem(Exception):
    def __init__(self, status, code, message, data=None):
        self.status, self.code, self.message, self.data = status, code, message, data


def result(data=None, status=200, code=0, msg="ok", headers=None):
    return JSONResponse(
        {"code": code, "msg": msg, "data": {} if data is None else data, "server_time": iso(now())},
        status_code=status,
        headers={"Cache-Control": "no-store", **(headers or {})},
    )


@dataclass(frozen=True)
class Identity:
    owner: str
    device: str


def authenticate(request: Request) -> Identity:
    headers = request.headers
    key, device, owner = (headers.getlist(k) for k in ("X-Api-Key", "X-Device-Id", "X-Owner-Key"))
    if len(key) != 1 or not hmac.compare_digest(key[0].encode(), settings.api_key.encode()):
        raise Problem(401, 1002, "API 密钥不匹配")
    if len(device) != 1 or not KEY.fullmatch(device[0]):
        raise Problem(401, 1002, "缺少有效设备标识")
    if len(owner) != 1 or not KEY.fullmatch(owner[0]):
        raise Problem(401, 1002, "请提供同步键，默认 default")
    if settings.allowed and owner[0] not in settings.allowed:
        raise Problem(403, 1003, "同步键不在白名单中")
    return Identity(owner[0], device[0])


def current(
    request: Request,
    key=Depends(APIKeyHeader(name="X-Api-Key", auto_error=False, scheme_name="ApiKey")),
    device=Depends(APIKeyHeader(name="X-Device-Id", auto_error=False, scheme_name="DeviceId")),
    owner=Depends(APIKeyHeader(name="X-Owner-Key", auto_error=False, scheme_name="OwnerKey")),
):
    return request.state.identity


User = Annotated[Identity, Depends(current)]


class Limiter:
    def __init__(self, rate):
        self.rate = rate
        self.buckets = OrderedDict()
        self.lock = Lock()

    def retry_after(self, ip):
        t = time.monotonic()
        with self.lock:
            q = self.buckets.setdefault(ip, deque())
            self.buckets.move_to_end(ip)
            if len(self.buckets) > 4096:
                self.buckets.popitem(last=False)
            while q and q[0] <= t - 60:
                q.popleft()
            if len(q) >= self.rate * 30:
                return max(1, int(q[0] + 61 - t))
            if len(q) >= self.rate and q[-self.rate] > t - 1:
                return 1
            q.append(t)
            return 0
