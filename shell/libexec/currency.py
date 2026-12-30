"""Fetch one reference-rate pair, keeping a private offline cache."""

import json
import math
import os
import re
import sys
import time
from pathlib import Path


def main(base, quote):
    if not all(re.fullmatch(r"[A-Z]{3}", c) for c in (base, quote)):
        raise ValueError("Invalid currency")
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "desk-currency"
    cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    path = cache / f"{base}-{quote}.json"
    try:
        previous = json.loads(path.read_text())
    except (OSError, ValueError):
        previous = None
    if (
        not isinstance(previous, dict)
        or previous.get("base") != base
        or previous.get("quote") != quote
        or not isinstance(previous.get("fetched"), (int, float))
        or not isinstance(previous.get("rate"), (int, float))
        or not math.isfinite(previous["rate"])
        or not 0 < previous["rate"] < 1e15
        or not isinstance(previous.get("date"), str)
        or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", previous["date"])
    ):
        previous = None
    if previous and 0 <= time.time() - previous.get("fetched", 0) < 12 * 3600:
        return previous
    import urllib.request

    try:
        url = f"https://api.frankfurter.dev/v2/rate/{base}/{quote}"
        with urllib.request.urlopen(url, timeout=5) as response:
            payload = response.read(65537)
            if len(payload) > 65536:
                raise ValueError("Response too large")
            data = json.loads(payload)
        if (
            not isinstance(data, dict)
            or data.get("base") != base
            or data.get("quote") != quote
            or not isinstance(data.get("rate"), (int, float))
            or not 0 < data["rate"] < 1e15
            or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", data.get("date", ""))
        ):
            raise ValueError("Invalid response")
        data["fetched"] = time.time()
        tmp = path.with_suffix(f".{os.getpid()}.tmp")
        try:
            with os.fdopen(os.open(tmp, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600), "w") as f:
                json.dump(data, f)
            os.replace(tmp, path)
        finally:
            tmp.unlink(missing_ok=True)
        return data
    except (OSError, ValueError):
        return (
            {**previous, "offline": True}
            if previous
            else {"base": base, "quote": quote, "error": "Rate unavailable"}
        )


if __name__ == "__main__":
    print(json.dumps(main(*sys.argv[1:])), flush=True)
