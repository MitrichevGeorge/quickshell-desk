"""Small HTTPS LibreSpeed client with streaming JSON output."""

import asyncio
import itertools
import json
import os
import statistics
import time
from contextlib import AsyncExitStack

import aiohttp
import net_routes

SERVERS = {
    "Prague": "https://speedtest.cesnet.cz/backend/",
    "Frankfurt": "https://speed.fs-it.systems/backend/",
    "Belgrade": "https://speedtest1.sox.rs/librespeed/backend/",
}
ERRORS = (aiohttp.ClientError, TimeoutError, OSError, ValueError)
MIB = 1024**2
BLOCK = os.urandom(MIB)


def send(**data):
    print(json.dumps(data), flush=True)


async def request(client, base, size=0):
    start = time.monotonic()
    async with client.request(
        "POST" if size else "GET",
        base + "empty.php",
        data=BLOCK[:size] if size else None,
        allow_redirects=False,
        params={"r": str(time.monotonic_ns())},
    ) as response:
        if response.status not in (200, 204) or await response.content.read(1):
            raise ValueError("Unexpected response")
    return (time.monotonic() - start) * 1000


def download(client, base, count):
    return client.get(
        base + "garbage.php",
        allow_redirects=False,
        params={"ckSize": count, "r": str(time.monotonic_ns())},
    )


def validate(response):
    if response.status != 200 or response.content_type != "application/octet-stream":
        raise ValueError("Unexpected payload")


async def qualify(client, name, base):
    try:
        async with asyncio.timeout(4):
            await request(client, base, 16384)
            async with download(client, base, 1) as response:
                validate(response)
                await response.content.readexactly(65536)
            samples = [await request(client, base) for _ in range(5)]
            return statistics.median(samples), name, samples
    except (asyncio.IncompleteReadError, *ERRORS):
        return None


async def measure(client, base, phase):
    upload = phase == "upload"
    total = 0
    reserved = 0
    start = time.monotonic()
    last = start
    duration = 6
    limit = 48 * MIB
    offset = 0.12 if not upload else 0.56

    async def stream():
        nonlocal total, reserved, last
        size = 128 * 1024 if upload else 4 * MIB
        try:
            while reserved + size <= limit:
                reserved += size
                if upload:
                    elapsed = await request(client, base, size)
                    total += size
                    last = time.monotonic()
                    if elapsed < 400:
                        size = min(size * 2, MIB)
                else:
                    async with download(client, base, size // MIB) as response:
                        validate(response)
                        async for chunk in response.content.iter_chunked(65536):
                            total += len(chunk)
                            last = time.monotonic()
        except ERRORS:
            return

    tasks = [asyncio.create_task(stream()) for _ in range(3)]
    try:
        while True:
            elapsed = time.monotonic() - start
            finished = all(task.done() for task in tasks) or elapsed >= duration
            rate = total * 8 / (max(0.001, elapsed) * 1e6)
            if finished and (not total or time.monotonic() - last > 3):
                rate = None
            fraction = 1 if finished else max(elapsed / duration, total / limit)
            send(phase=phase, progress=offset + fraction * 0.44, **{phase: rate or None})
            if finished:
                return rate
            await asyncio.wait(tasks, timeout=0.25)
    finally:
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)


async def main(routes):
    if "Xray" in routes and not net_routes.available():
        send(error="Xray unavailable")
        return
    async with AsyncExitStack() as stack:
        clients = {}
        for route in routes:
            clients[route] = await stack.enter_async_context(
                aiohttp.ClientSession(
                    proxy=net_routes.PROXY if route == "Xray" else None,
                    trust_env=False,
                    timeout=aiohttp.ClientTimeout(total=7),
                    headers={
                        "Accept-Encoding": "identity",
                        "Cache-Control": "no-cache",
                    },
                )
            )
        candidates = await asyncio.gather(
            *(
                qualify(client, name, base)
                for client in clients.values()
                for name, base in SERVERS.items()
            )
        )
        scores = {route: {} for route in routes}
        for index, result in enumerate(candidates):
            if result:
                ping, name, samples = result
                scores[routes[index // len(SERVERS)]][name] = (ping, samples)
        common = set.intersection(*(set(group) for group in scores.values()))
        if not common:
            missing = next((route for route in routes if not scores[route]), None)
            send(error=f"{missing} · No speed server" if missing else "No shared speed server")
            return
        name = min(common, key=lambda n: sum(group[n][0] for group in scores.values()))
        errors = []
        for route, client in clients.items():
            ping, samples = scores[route][name]
            jitter = statistics.mean(abs(a - b) for a, b in itertools.pairwise(samples))
            send(route=route, server=name, ping=ping, jitter=jitter)
            down = await measure(client, SERVERS[name], "download")
            up = await measure(client, SERVERS[name], "upload")
            if not (down and up):
                errors.append(route)
        if errors:
            send(error=" + ".join(errors) + " · Incomplete")
        else:
            send(done=True)


if __name__ == "__main__":
    asyncio.run(main(net_routes.routes()))
