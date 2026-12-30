"""Private per-link device snapshots for the desktop Wi-Fi picker."""

import contextlib
import hashlib
import ipaddress
import json
import os
import re
import tempfile
import time
from pathlib import Path

from wifi_discovery import SERVICES

DIRECTORY = (
    Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "quickshell/desk-wifi"
)
MAX_AGE = 7 * 86400
MAX_BYTES = 2 * 1024 * 1024
MAX_LINKS = 12


def key_for(device):
    """Keep distinct profiles, access points and IP networks separate."""
    connection = device.get_active_connection()
    ap = device.get_active_access_point()
    if not connection or not ap or not connection.get_uuid() or not ap.get_bssid():
        return ""
    cfg = device.get_ip4_config()
    networks = (
        sorted(
            str(ipaddress.ip_network((a.get_address(), a.get_prefix()), strict=False))
            for a in cfg.get_addresses()
        )
        if cfg
        else []
    )
    link = [
        connection.get_uuid(),
        ap.get_bssid().lower(),
        cfg.get_gateway() if cfg else None,
        networks,
    ]
    return hashlib.blake2s(json.dumps(link).encode(), digest_size=16).hexdigest()


def valid_key(key):
    return isinstance(key, str) and re.fullmatch("[a-f0-9]{32}", key) is not None


def _valid_peer(peer):
    if not isinstance(peer, dict):
        return False
    if not all(isinstance(peer.get(k), str) for k in ("mac", "name", "vendor", "state")):
        return False
    ips, sources = peer.get("ips"), peer.get("sources")
    services = peer.get("services", [])
    if not isinstance(services, list) or not all(
        isinstance(s, str) and s in SERVICES for s in services
    ):
        return False
    if not isinstance(ips, list) or not ips or not isinstance(sources, list):
        return False
    return all(isinstance(a, str) and ipaddress.ip_address(a) for a in ips) and all(
        isinstance(source, str) for source in sources
    )


def load(key):
    if not valid_key(key):
        return None
    path = DIRECTORY / (key + ".json")
    try:
        if path.stat().st_size > MAX_BYTES:
            return None
        data = json.loads(path.read_bytes())
        if (
            isinstance(data, dict)
            and data.get("key") == key
            and data.get("version") == 1
            and 0 <= time.time() - data["saved"] <= MAX_AGE
            and isinstance(data["sources"], list)
            and all(isinstance(s, str) for s in data["sources"])
            and isinstance(data["devices"], list)
            and all(_valid_peer(p) for p in data["devices"])
        ):
            return data
    except (OSError, KeyError, TypeError, ValueError, RecursionError, OverflowError):
        pass
    return None


def save(snapshot):
    """Commit a complete result only. Never truncate a known-good snapshot."""
    key = snapshot["key"]
    if not valid_key(key):
        return False
    payload = json.dumps(snapshot, separators=(",", ":"), allow_nan=False).encode()
    if len(payload) > MAX_BYTES:
        return False
    temp = None
    try:
        DIRECTORY.mkdir(mode=0o700, parents=True, exist_ok=True)
        with tempfile.NamedTemporaryFile(dir=DIRECTORY, prefix=".new-", delete=False) as out:
            temp = Path(out.name)
            out.write(payload)
        os.replace(temp, DIRECTORY / (key + ".json"))
    except OSError:
        if temp is not None:
            with contextlib.suppress(OSError):
                temp.unlink(missing_ok=True)
        return False
    try:
        files = sorted(DIRECTORY.glob("*.json"), key=lambda f: f.stat().st_mtime, reverse=True)
        for i, file in enumerate(files):
            if valid_key(file.stem) and (
                i >= MAX_LINKS or time.time() - file.stat().st_mtime > MAX_AGE
            ):
                file.unlink(missing_ok=True)
    except OSError:
        pass
    return True
