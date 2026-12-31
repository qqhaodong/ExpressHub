import asyncio
import logging
from contextlib import asynccontextmanager, suppress

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from starlette.exceptions import HTTPException

from . import maintenance
from .db import ENGINE, tables
from .deps import Limiter, Problem, authenticate, result, settings
from .routers import accounts, logs, packages, pickups, sync

ROOT = "/api/v1"
VERSION = "1.0.0"


@asynccontextmanager
async def lifespan(app):
    task = asyncio.create_task(maintenance.run())
    yield
    task.cancel()
    with suppress(asyncio.CancelledError):
        await task
    ENGINE.dispose()


app = FastAPI(title="快递聚合助手 · 记录同步", version=VERSION, lifespan=lifespan, redoc_url=None)
limiter = Limiter(settings.rate)


@app.exception_handler(Problem)
async def business(request: Request, exc: Problem):
    return result(exc.data, exc.status, exc.code, exc.message)


@app.exception_handler(RequestValidationError)
async def validation(request: Request, exc: RequestValidationError):
    # Never echo request input, which might contain an accidentally submitted credential.
    error = exc.errors()[0]
    field = ".".join(str(k)[:48] for k in error["loc"] if isinstance(k, (int, str)))
    if error["type"] == "extra_forbidden":
        field = "不支持的字段"
    return result(None, 400, 1001, f"参数无效 · {field}")


@app.exception_handler(SQLAlchemyError)
async def unavailable(request: Request, exc):
    logging.error("Database operation failed (%s)", type(exc).__name__)
    return result({"db": "error"}, 503, 5001, "远端记录库暂时不可用")


@app.exception_handler(HTTPException)
async def http_error(request, exc):
    return result(None, exc.status_code, 2001 if exc.status_code == 404 else 1001, "请求路径或方法无效")


@app.middleware("http")
async def guard(request: Request, call_next):
    if request.url.path != ROOT + "/health" or request.method != "GET":
        delay = limiter.retry_after(request.client.host if request.client else "unknown")
        if delay:
            return result(None, 429, 1029, "请求过于频繁", {"Retry-After": str(delay)})
        try:
            request.state.identity = authenticate(request)
        except Problem as exc:
            return await business(request, exc)
        if request.method == "POST":
            size = 0
            if request.headers.get("content-type", "").split(";")[0].lower() != "application/json":
                return result(None, 400, 1001, "请使用 application/json")
            chunks = []
            async for chunk in request.stream():
                size += len(chunk)
                if size > 4 * 1024 * 1024:
                    return result(None, 413, 1001, "请拆分同步批次")
                chunks.append(chunk)
            request._body = b"".join(chunks)
    try:
        return await call_next(request)
    except Exception as exc:
        logging.error("Unhandled application error (%s)", type(exc).__name__)
        return result(None, 500, 5000, "服务内部错误")


@app.get(ROOT + "/health")
def health():
    with ENGINE.connect() as conn:
        t = tables(conn)
        conn.execute(select(t.user_settings.c.setting_key).limit(1))
    return result({"status": "up", "db": "ok", "version": VERSION})


for module in (accounts, packages, pickups, sync, logs):
    app.include_router(module.router, prefix=ROOT)
