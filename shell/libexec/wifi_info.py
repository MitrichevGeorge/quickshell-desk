"""Wi-Fi driver statistics, local neighbors and advertised devices."""

import ipaddress
import json
import re
import subprocess
import sys
import time
from pathlib import Path

import wifi_cache
from wifi_discovery import SERVICES


def read(*args):
    return subprocess.check_output(
        args, text=True, errors="replace", stderr=subprocess.DEVNULL, timeout=2
    )


def field(text, key):
    match = re.search(r"(?m)^\s*" + re.escape(key) + r":[ \t]*(.*)$", text)
    return match[1].strip() if match else ""


def capabilities(cache, bssid, freq):
    for block in re.split(r"(?m)^BSS ", cache)[1:]:
        if not block.lower().startswith(bssid.lower() + "("):
            continue
        modes = []
        rates = set(
            re.findall(
                r"\d+\.\d+",
                field(block, "Supported rates") + " " + field(block, "Extended supported rates"),
            )
        )
        if freq < 3000 and rates.intersection({"1.0", "2.0", "5.5", "11.0"}):
            modes.append("b")
        if freq < 5925 and rates.intersection({"6.0", "12.0", "24.0", "54.0"}):
            modes.append("a" if freq >= 4900 else "g")
        for flag, suffix in [("HT", "n"), ("VHT", "ac"), ("HE", "ax"), ("EHT", "be")]:
            if re.search(r"^\s*" + flag + r" capabilities\b", block, re.MULTILINE | re.IGNORECASE):
                modes.append(suffix)
        if modes:
            return "802.11" + "/".join(modes)
    return ""


def radio(station, freq):
    result = {}
    modes = []
    for direction in ("rx", "tx"):
        raw = field(station, direction + " bitrate")
        rate = re.match(r"(\d+(?:\.\d+)?) MBit/s", raw)
        if rate:
            result[direction] = f"{float(rate[1]):g} Mbps"
        mcs = re.search(r"\b(?:(EHT|HE|VHT)-)?MCS (\d+)", raw)
        streams = re.search(r"NSS (\d+)", raw)
        if mcs:
            modes.append([None, "VHT", "HE", "EHT"].index(mcs[1]))
            result[direction + "Mode"] = (
                "MCS " + mcs[2] + (" · " + streams[1] + " SS" if streams else "")
            )
    if modes:
        result["mode"] = ["802.11n", "802.11ac", "802.11ax", "802.11be"][max(modes)]
        result["wifi"] = "Wi-Fi " + ["4", "5", "6E" if freq >= 5925 else "6", "7"][max(modes)]
    signal = re.match(r"-?\d+", field(station, "signal"))
    if signal:
        result["signal"] = signal[0] + " dBm"
    for name, key in [("WMM/WME", "wmm"), ("MFP", "mfp")]:
        val = field(station, name)
        if val in ("yes", "no"):
            result[key] = "On" if val == "yes" else "Off"
    duration = re.match(r"\d+", field(station, "connected time"))
    if duration:
        minutes = int(duration[0]) // 60
        result["duration"] = (
            f"{minutes // 60}h {minutes % 60:02}m"
            if minutes >= 60
            else f"{minutes}m"
            if minutes
            else "<1m"
        )
    return result


def watch(dev):
    last = ""
    supported = ""
    freq = 0
    while True:
        try:
            station = read("iw", "dev", dev, "station", "dump")
            ap = re.match(r"Station ([0-9a-fA-F:]{17}) ", station)
            if not ap:
                last = ""
                emit({})
            else:
                if last != ap[1]:
                    last = ap[1]
                    freq = 0
                    supported = ""
                    try:
                        info = read("iw", "dev", dev, "info")
                        channel = re.search(r"channel \d+ \((\d+) MHz\)", info)
                        if channel:
                            freq = int(channel[1])
                            # Only read the current BSS from the driver's existing cache.
                            supported = capabilities(
                                read("iw", "dev", dev, "scan", "dump"), last, freq
                            )
                    except (OSError, subprocess.SubprocessError):
                        pass
                emit(dict(radio(station, freq), supported=supported))
        except (OSError, subprocess.SubprocessError):
            emit({})
            return
        time.sleep(2)


def vendors(macs):
    prefixes = {m.replace(":", "")[:6] for m in macs if not int(m[:2], 16) & 2}
    names = {}
    if not prefixes:
        return names
    try:
        with Path("/usr/share/hwdata/oui.txt").open(errors="replace") as file:
            for line in file:
                if line[:6] in prefixes and "(base 16)" in line:
                    names[line[:6]] = line.split("(base 16)", 1)[1].strip()
                    if len(names) == len(prefixes):
                        break
    except OSError:
        pass
    return names


def ip_order(value):
    addr = ipaddress.ip_address(value)
    return addr.version, int(addr)


def neighbors(rows, announcements=(), local=()):
    """Combine the kernel table with announcements, preferring known MACs."""
    local_ips = {addr.ip for addr in local}
    networks = {addr.network for addr in local}
    by_ip = {}
    states = {
        "REACHABLE": "Reachable",
        "STALE": "Stale",
        "PERMANENT": "Static",
        "DELAY": "Delay",
        "PROBE": "Probing",
        "NOARP": "No ARP",
    }
    for row in rows:
        mac = (row.get("lladdr") or "").upper()
        if mac and (
            not re.fullmatch(r"(?:[0-9A-F]{2}:){5}[0-9A-F]{2}", mac)
            or int(mac[:2], 16) & 1
            or mac == "00:00:00:00:00:00"
        ):
            continue
        raw = row.get("state") or []
        state = next((states[s] for s in states if s in raw), None)
        try:
            addr = ipaddress.ip_address(row.get("dst"))
        except ValueError:
            continue
        if (
            not state
            or addr in local_ips
            or addr.is_multicast
            or addr.is_unspecified
            or addr.is_loopback
        ):
            continue
        if not mac and state != "Reachable":
            continue
        by_ip[str(addr)] = (mac, state)

    # A host may advertise several services and both IPv4 and IPv6. Treat a
    # hostname as a hint only; never merge conflicting hardware addresses.
    names, sources, services = {}, {}, {}
    for source, host, value, *extra in announcements:
        try:
            addr = ipaddress.ip_address(value)
        except ValueError:
            continue
        if (
            addr in local_ips
            or addr.is_multicast
            or addr.is_unspecified
            or addr.is_loopback
            or not any(addr in net for net in networks)
        ):
            continue
        ip = str(addr)
        sources.setdefault(ip, set()).add(source)
        if extra and extra[0] in SERVICES:
            services.setdefault(ip, set()).add(extra[0])
        name = "".join(c for c in host.rstrip(".") if c.isprintable())[:253]
        if name:
            names.setdefault(ip, name.removesuffix(".local"))
        by_ip.setdefault(ip, ("", "Advertised"))

    # A bridge may advertise a single link-layer address for multiple hosts.
    # Split only when different host names corroborate different IPv4 clients.
    mac_names = {}
    for ip, (mac, _) in by_ip.items():
        if mac and ip in names and ":" not in ip:
            mac_names.setdefault(mac, set()).add(names[ip].casefold())

    def identity(ip):
        mac = by_ip[ip][0]
        if len(mac_names.get(mac, ())) > 1:
            return (mac, names.get(ip, "").casefold())
        return mac

    # Two printers can share a name. Only pair an unambiguous dual-stack pair.
    by_name = {}
    for ip, name in names.items():
        by_name.setdefault(name.casefold(), []).append(ip)
    paired = {}
    for name, ips in by_name.items():
        if len(ips) != 2 or (":" in ips[0]) == (":" in ips[1]):
            continue
        left, right = ips
        key = identity(left) or identity(right) or "name:" + name
        paired[left] = paired[right] = key

    groups = {}
    for ip, (mac, state) in by_ip.items():
        name = names.get(ip, "")
        key = identity(ip) or paired.get(ip, ip)
        group = groups.setdefault(
            key,
            {
                "mac": mac,
                "ips": [],
                "state": state,
                "name": "",
                "sources": [],
                "services": set(),
            },
        )
        group["mac"] = group["mac"] or mac
        group["ips"].append(ip)
        group["name"] = group["name"] or name
        group["sources"] = sorted(set(group["sources"]) | sources.get(ip, set()))
        group["services"].update(services.get(ip, ()))
        if state == "Reachable" or group["state"] == "Advertised":
            group["state"] = state
    vendors_by_prefix = vendors(item["mac"] for item in groups.values() if item["mac"])
    for item in groups.values():
        mac = item["mac"]
        item["services"] = [s for s in SERVICES if s in item["services"]]
        item["ips"].sort(key=ip_order)
        private = mac and int(mac[:2], 16) & 2
        item["vendor"] = vendors_by_prefix.get(
            mac.replace(":", "")[:6], "Private MAC" if private else ""
        )
    return sorted(
        groups.values(),
        key=lambda p: (p["state"] != "Reachable", ip_order(p["ips"][0])),
    )


def local_link(device):
    data = json.loads(read("ip", "-j", "address", "show", "dev", device))
    if not data or data[0].get("ifname") != device:
        raise ValueError("Interface disappeared")
    row = data[0]
    local = frozenset(
        ipaddress.ip_interface(f"{a['local']}/{a['prefixlen']}")
        for a in row.get("addr_info", [])
        if a.get("family") in ("inet", "inet6")
    )
    return row["ifindex"], row.get("address"), local


def cached(device):
    return json.loads(read("ip", "-j", "neigh", "show", "dev", device))


def verify_link(device, expected):
    if not expected:
        return
    from wifi import NM, adapter

    manager = NM.Client.new(None)
    active = adapter(manager)
    if (
        not active
        or active.get_iface() != device
        or active.get_state() != NM.DeviceState.ACTIVATED
        or wifi_cache.key_for(active) != expected
    ):
        raise ValueError("Network changed")


def discover(device, key="", manual=False):
    from wifi_discovery import browse

    link = local_link(device)
    if not (Path("/sys/class/net") / device / "wireless").is_dir():
        raise ValueError("Wi-Fi interface required")
    verify_link(device, key)
    initial = cached(device)
    if not manual:
        emit({"devices": neighbors(initial, local=link[2]), "pending": True})
    hosts, sources = browse(device)
    if local_link(device) != link:
        raise ValueError("Network changed")
    # Keep sightings during this check only. A later FAILED entry or a new
    # owner of the same address supersedes the earlier neighbor.
    rows = {r["dst"]: r for r in initial + cached(device) if r.get("dst")}
    peers = neighbors(rows.values(), hosts, link[2])
    verify_link(device, key)
    snapshot = {
        "version": 1,
        "key": key,
        "saved": int(time.time()),
        "devices": peers,
        "sources": sources,
    }
    if key and not wifi_cache.save(snapshot):
        snapshot["cacheError"] = True
    emit(snapshot)


def emit(data):
    print(json.dumps(data), flush=True)


if __name__ == "__main__":
    op, device = sys.argv[1:3]
    key = sys.argv[3] if len(sys.argv) > 3 else ""
    if op == "link":
        watch(device)
    elif op in ("neighbors", "discover", "refresh"):
        try:
            if op in ("discover", "refresh"):
                discover(device, key, manual=op == "refresh")
            else:
                emit({"devices": neighbors(cached(device))})
        except (OSError, subprocess.SubprocessError, ValueError, KeyError):
            emit({"error": True})
