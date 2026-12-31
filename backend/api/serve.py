"""One container with HTTP for commissioning and optional HTTPS on port 8443."""

import asyncio
from pathlib import Path

import uvicorn


async def main():
    options = dict(app="api.main:app", host="0.0.0.0", proxy_headers=False, access_log=False)  # noqa: S104 - Docker port mapping
    http = uvicorn.Server(uvicorn.Config(**options, port=8080))
    servers = [http]
    if Path("/ssl/server.crt").is_file():
        servers.append(
            uvicorn.Server(
                uvicorn.Config(
                    **options,
                    port=8443,
                    lifespan="off",
                    ssl_certfile="/ssl/server.crt",
                    ssl_keyfile="/ssl/server.key",
                )
            )
        )
    # Both listeners share one ASGI app, pool and rate limiter. Stop both on either exit.
    tasks = [asyncio.create_task(server.serve()) for server in servers]
    try:
        await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
    finally:
        for server in servers:
            server.should_exit = True
        await asyncio.gather(*tasks)


if __name__ == "__main__":
    asyncio.run(main())
