"""HTTPS reachability probes, six attempts per endpoint."""

import asyncio
import json
import os
import signal
import sys
import time

import net_routes

RU_CA = os.getenv("DESK_RU_CA_DIR")

SITES = [
    ("RU", "Yandex", "https://yandex.ru/"),
    ("RU", "VK", "https://vk.com/"),
    ("RU", "Gosuslugi", "https://www.gosuslugi.ru/"),
    ("RU", "Mail.ru", "https://mail.ru/"),
    ("RU", "RBC", "https://www.rbc.ru/"),
    ("RU", "T-Bank", "https://www.tbank.ru/"),
    ("RU", "Sber", "https://www.sberbank.ru/"),
    ("RU", "Kaspersky", "https://www.kaspersky.ru/"),
    ("Global", "Google", "https://www.google.com/"),
    ("Global", "YouTube", "https://www.youtube.com/"),
    ("Global", "Cloudflare", "https://www.cloudflare.com/"),
    ("Global", "GitHub", "https://github.com/"),
    ("Global", "Wikipedia", "https://www.wikipedia.org/"),
    ("Global", "Microsoft", "https://www.microsoft.com/"),
    ("Global", "Apple", "https://www.apple.com/"),
    ("Global", "DuckDuckGo", "https://duckduckgo.com/"),
]


def emit(data):
    print(json.dumps(data, ensure_ascii=False), flush=True)


async def main(routes=("Direct",)):
    if "Xray" in routes and not net_routes.available():
        emit({"error": "Xray unavailable"})
        return
    children = set()

    def stop(signum, frame):
        for child in list(children):
            try:
                child.terminate()
            except ProcessLookupError:
                pass
        sys.exit(128 + signum)

    signal.signal(signal.SIGTERM, stop)
    sem = asyncio.Semaphore(12)

    async def probe(group, name, url, route):
        flags = (
            ["--noproxy", "*"]
            if route == "Direct"
            else ["--proxy", net_routes.PROXY, "--noproxy", ""]
        )
        ok = 0
        lat = []
        codes = {}
        for i in range(6):
            async with sem:
                t = time.monotonic()
                try:
                    p = await asyncio.create_subprocess_exec(
                        "curl",
                        "-q",
                        *flags,
                        *(["--capath", str(RU_CA)] if group == "RU" and RU_CA else []),
                        "--connect-timeout",
                        "4",
                        "--max-time",
                        "7",
                        "--silent",
                        "--output",
                        "/dev/null",
                        "--write-out",
                        "%{http_code}",
                        url,
                        stdout=asyncio.subprocess.PIPE,
                        stderr=asyncio.subprocess.DEVNULL,
                    )
                    children.add(p)
                    try:
                        out, _ = await p.communicate()
                    finally:
                        children.discard(p)
                    code = out.decode("ascii", "replace").strip()
                    if p.returncode == 0 and code.isdigit() and 200 <= int(code) < 400:
                        ok += 1
                        lat.append(round((time.monotonic() - t) * 1000))
                    if p.returncode:
                        code = {
                            6: "DNS",
                            7: "Offline",
                            28: "Timeout",
                            35: "TLS",
                            60: "Cert",
                        }.get(p.returncode, "Error")
                    codes[code] = codes.get(code, 0) + 1
                except OSError:
                    codes["ERR"] = codes.get("ERR", 0) + 1
            emit(
                {
                    "type": "site",
                    "route": route,
                    "group": group,
                    "name": name,
                    "attempt": i + 1,
                    "ok": ok,
                    "ms": round(sum(lat) / len(lat)) if lat else None,
                    "codes": codes,
                }
            )

    await asyncio.gather(*(probe(*s, route) for s in SITES for route in routes))
    emit({"type": "done"})


if __name__ == "__main__":
    asyncio.run(main(net_routes.routes()))
