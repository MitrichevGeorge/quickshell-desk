"""NetworkManager bridge for the Quickshell picker. No secrets in command lines."""

import json
import os
import pwd
import socket
import subprocess
import sys
import time
import uuid
from pathlib import Path

import gi
import wifi_cache

gi.require_version("NM", "1.0")
from gi.repository import NM, GLib

WIRELESS = NM.SETTING_WIRELESS_SETTING_NAME
FLAGS = getattr(NM, "80211ApSecurityFlags")
CLOCK = time.CLOCK_BOOTTIME


class ActionError(Exception):
    pass


def output(result):
    print(json.dumps(result, ensure_ascii=True), flush=True)


def security(ap):
    rsn = ap.get_rsn_flags()
    caps = rsn | ap.get_wpa_flags()
    if caps & (FLAGS.KEY_MGMT_802_1X | FLAGS.KEY_MGMT_EAP_SUITE_B_192):
        return "eap", "Enterprise"
    if caps & FLAGS.KEY_MGMT_SAE:
        return ("wpa-psk", "WPA2/3") if caps & FLAGS.KEY_MGMT_PSK else ("sae", "WPA3")
    if caps & (FLAGS.KEY_MGMT_OWE | FLAGS.KEY_MGMT_OWE_TM):
        return "owe", "Enhanced open"
    if caps & FLAGS.KEY_MGMT_PSK:
        return "wpa-psk", "WPA2" if rsn else "WPA"
    return ("legacy", "Legacy") if int(ap.get_flags()) & 1 else ("open", "Open")


def label(ssid):
    return NM.utils_ssid_to_utf8(ssid.get_data()) if ssid else ""


def band(freq):
    if freq >= 57000:
        return "60 GHz"
    if freq >= 5925:
        return "6 GHz"
    if freq >= 4900:
        return "5 GHz"
    return "2.4 GHz" if freq else ""


def point(ap):
    f = ap.get_frequency()
    auth, sec = security(ap)
    return {
        "name": label(ap.get_ssid()),
        "ap": ap.get_path(),
        "bssid": ap.get_bssid(),
        "auth": auth,
        "security": sec,
        "signal": ap.get_strength(),
        "freq": f,
        "band": band(f),
        "channel": NM.utils_wifi_freq_to_channel(f),
        "width": ap.get_bandwidth(),
        "rate": round(ap.get_max_bitrate() / 1000),
    }


def profile(p):
    cfg = p.get_setting_connection()
    wifi = p.get_setting_wireless()
    ws = p.get_setting_wireless_security()
    mode = ws.get_key_mgmt() if ws else "open"
    sec = {
        "sae": "WPA3",
        "wpa-psk": "WPA Personal",
        "wpa-eap": "Enterprise",
        "owe": "Enhanced open",
        "open": "Open",
    }.get(mode, "Other")
    return {
        "name": label(wifi.get_ssid()) or p.get_id(),
        "profile": p.get_id(),
        "uuid": p.get_uuid(),
        "auto": cfg.get_autoconnect(),
        "stamp": cfg.get_timestamp(),
        "hidden": wifi.get_hidden(),
        "security": sec,
        "auth": mode,
    }


def networks(client, device):
    active = device.get_active_access_point() if device else None
    ac = device.get_active_connection() if device else None
    active_id = ac.get_uuid() if ac else ""
    saved = {}
    for p in client.get_connections():
        if p.get_connection_type() != WIRELESS:
            continue
        w = p.get_setting_wireless()
        if not w or w.get_mode() not in ("infrastructure", None):
            continue
        saved[p.get_uuid()] = p
    saved_rows = {uid: profile(p) for uid, p in saved.items()}
    for uid, row in saved_rows.items():
        row["active"] = uid == active_id
        row["bound"] = saved[uid].get_interface_name() or ""
        row["compatible"] = bool(device and device.connection_valid(saved[uid]))
    by_ssid = {}
    for uid, p in saved.items():
        raw = p.get_setting_wireless().get_ssid()
        if raw:
            by_ssid.setdefault(raw.get_data(), []).append(uid)
    nearby = {}
    aps = device.get_access_points() if device else []
    for ap in sorted(aps, key=lambda x: x.get_strength(), reverse=True):
        ssid = ap.get_ssid()
        if not ssid or not ssid.get_data().strip(b"\x00"):
            continue
        row = point(ap)
        raw = ssid.get_data()
        key = (raw, row["auth"])
        row["active"] = active is not None and ap.get_path() == active.get_path()
        matches = [
            uid
            for uid in by_ssid.get(raw, [])
            if saved_rows[uid]["compatible"] and ap.connection_valid(saved[uid])
        ]
        for uid in matches:
            sr = saved_rows[uid]
            if "ap" not in sr or row["active"]:
                is_current = sr["active"]
                sr.update(row)
                sr["active"] = is_current
        if matches:
            uid = max(matches, key=lambda u: (u == active_id, saved_rows[u]["stamp"]))
            row.update(
                {
                    k: v
                    for k, v in saved_rows[uid].items()
                    if k in ("uuid", "profile", "auto", "stamp", "hidden")
                }
            )
        if key in nearby:
            old = nearby[key]
            bands = set(old["bands"] + [row["band"]])
            if not row["active"] and (old["active"] or old.get("uuid") or not row.get("uuid")):
                row = old
            row["bands"] = sorted(bands)
        else:
            row["bands"] = [row["band"]]
        nearby[key] = row
    current = next((x for x in nearby.values() if x["active"]), None)
    if active and ac:
        if current is None:
            current = point(active)
        current.update(active=True, uuid=active_id)
        if active_id in saved:
            current["auto"] = saved[active_id].get_setting_connection().get_autoconnect()
    available = [x for x in nearby.values() if not x["active"]]
    available.sort(key=lambda x: (not x.get("uuid"), -x["signal"], x["name"].casefold()))
    profiles = sorted(
        saved_rows.values(),
        key=lambda x: (
            not x["active"],
            not x.get("ap"),
            not x["compatible"],
            -x["stamp"],
            x["name"].casefold(),
        ),
    )
    return {"nearby": available, "saved": profiles, "current": current}


def speed(n):
    for unit in ["B", "KiB", "MiB", "GiB"]:
        if n < 1024 or unit == "GiB":
            return f"{n:.0f} {unit}/s" if n >= 100 or unit == "B" else f"{n:.1f} {unit}/s"
        n /= 1024


def counters(iface):
    try:
        base = Path("/sys/class/net") / iface / "statistics"
        return tuple(int((base / f"{k}_bytes").read_text()) for k in ("rx", "tx"))
    except OSError:
        return 0, 0


def rssi(iface):
    try:
        for line in Path("/proc/net/wireless").read_text().splitlines():
            if line.strip().startswith(iface + ":"):
                return str(int(float(line.split()[3]))) + " dBm"
    except (ValueError, IndexError, OSError):
        pass
    return ""


def addresses(cfg):
    return [a.get_address() for a in cfg.get_addresses()] if cfg else []


def adapter(client):
    return max(
        (d for d in client.get_devices() if isinstance(d, NM.DeviceWifi)),
        key=lambda d: (d.get_state() == NM.DeviceState.ACTIVATED, d.get_managed()),
        default=None,
    )


def watch(client):
    prev = None
    last_list = None
    last_key = None

    def tick():
        nonlocal prev, last_list, last_key
        d = adapter(client)
        state = {
            "radio": bool(client.wireless_get_enabled()),
            "hardware": bool(client.wireless_hardware_get_enabled()),
            "running": client.get_nm_running(),
        }
        if d is None:
            rows = networks(client, None)
            rows.pop("current")
            msg = {"status": state, "current": None}
            if last_list != rows:
                msg["list"] = rows
                last_list = rows
            last_key = None
            output(msg)
            return True
        now = time.clock_gettime(CLOCK)
        name = d.get_iface()
        v4 = d.get_ip4_config()
        v6 = d.get_ip6_config()
        rx, tx = counters(name)
        down = up = "—"
        if prev and prev[0] == name and now > prev[1]:
            down, up = [
                speed(max(0, n - old) / (now - prev[1])) for n, old in zip((rx, tx), prev[2:])
            ]
        prev = (name, now, rx, tx)
        scan = d.get_last_scan()
        ac = d.get_active_connection()
        age = int(now - scan / 1000) if scan > 0 else -1
        connectivity = max(d.get_connectivity(socket.AF_INET), d.get_connectivity(socket.AF_INET6))
        key = wifi_cache.key_for(d) if d.get_state() == NM.DeviceState.ACTIVATED else ""
        state.update(
            deviceKey=key,
            device=name,
            managed=d.get_managed(),
            state=d.get_state().value_nick,
            connected=d.get_state() == NM.DeviceState.ACTIVATED,
            network=NM.ConnectivityState(connectivity).value_nick,
            ipv4=addresses(v4),
            ipv6=addresses(v6),
            gateway=v4.get_gateway() if v4 else "",
            dns=list(v4.get_nameservers()) if v4 else [],
            mac=d.get_hw_address(),
            scanAge=age,
            scan=scan,
            down=down,
            up=up,
            rate=round(d.get_bitrate() / 1000, 1),
            dbm=rssi(name),
            activeId=ac.get_uuid() if ac else "",
            metered=d.get_metered().value_nick in ("yes", "guess-yes"),
        )
        rows = networks(client, d)
        msg = {"status": state, "current": rows.pop("current")}
        if last_key != key:
            msg["deviceSnapshot"] = wifi_cache.load(key)
            last_key = key
        if last_list != rows:
            msg["list"] = rows
            last_list = rows
        output(msg)
        return True

    tick()
    GLib.timeout_add(1000, tick)
    GLib.MainLoop().run()


def nmcli(*params):
    result = subprocess.run(
        ["nmcli", "--wait", "35", *params], capture_output=True, timeout=42, check=False
    )
    if result.returncode:
        raise ActionError(
            {
                3: "Timed out · check the network",
                4: "Could not connect · check profile",
                6: "Could not remove profile",
                10: "Network is no longer available",
            }.get(result.returncode, "NetworkManager declined the action")
        )


def new_profile(raw, auth, secret, hidden):
    if not raw or len(raw) > 32:
        raise ActionError("SSID must be 1–32 bytes")
    if auth not in ("open", "owe", "sae", "wpa-psk"):
        raise ActionError("Use advanced settings for this network")
    c = NM.SimpleConnection.new()
    general = NM.SettingConnection.new()
    general.props.id = NM.utils_ssid_to_utf8(raw)
    general.props.uuid = str(uuid.uuid4())
    general.props.type = WIRELESS
    general.props.autoconnect = False
    general.add_permission("user", pwd.getpwuid(os.getuid()).pw_name, None)
    c.add_setting(general)
    w = NM.SettingWireless.new()
    w.props.ssid = GLib.Bytes.new(raw)
    w.props.hidden = hidden
    w.props.mode = "infrastructure"
    c.add_setting(w)
    if auth != "open":
        sec = NM.SettingWirelessSecurity.new()
        sec.props.key_mgmt = auth
        if auth in ("wpa-psk", "sae"):
            if not secret or (auth == "wpa-psk" and not NM.utils_wpa_psk_valid(secret)):
                raise ActionError("Check password length")
            sec.props.psk = secret
        c.add_setting(sec)
    c.normalize()
    c.verify()
    return c


def join(client, d, request):
    path = request.get("ap")
    if path:
        ap = d.get_access_point_by_path(path)
        if (
            not ap
            or not ap.get_ssid()
            or security(ap)[0] != request["auth"]
            or label(ap.get_ssid()) != request["name"]
        ):
            raise ActionError("Network changed · scan again")
        raw = ap.get_ssid().get_data()
    else:
        raw = request["name"].encode("utf-8")
    profile = new_profile(raw, request["auth"], request.get("secret", ""), not path)
    options = GLib.Variant("a{sv}", {"persist": GLib.Variant("s", "memory")})
    loop = GLib.MainLoop()
    error = ["Connection timed out"]
    handles = []

    def finish(msg):
        error[0] = msg
        loop.quit()
        return False

    def check(ac, *_args):
        if ac.get_state() == NM.ActiveConnectionState.ACTIVATED:
            finish("")
        elif ac.get_state() == NM.ActiveConnectionState.DEACTIVATED:
            finish("Could not connect · check credentials")

    def ready(source, result, *_args):
        try:
            ac, _ = source.add_and_activate_connection2_finish(result)
            handles.append(ac)
            ac.connect("notify::state", check)
            check(ac)
        except GLib.Error:
            finish("Connection rejected by NetworkManager")

    client.add_and_activate_connection2(profile, d, path or None, options, None, ready, None)
    GLib.timeout_add_seconds(45, lambda: finish("Connection timed out"))
    loop.run()
    if error[0]:
        if client.get_connection_by_uuid(profile.get_uuid()):
            nmcli("connection", "delete", "uuid", profile.get_uuid())
        raise ActionError(error[0])
    try:
        nmcli(
            "connection",
            "modify",
            "uuid",
            profile.get_uuid(),
            "connection.autoconnect",
            "yes" if request.get("auto") else "no",
        )
    except ActionError:
        return "Connected · profile not saved"
    return "Connected"


def action(client, req):
    op = req["op"]
    d = adapter(client)
    if not d or d.get_iface() != req.get("device"):
        raise ActionError("Adapter changed · reopen Wi-Fi")
    name = d.get_iface()
    if op == "scan":
        nmcli("device", "wifi", "rescan", "ifname", name)
        return "Scanning…"
    if op == "radio":
        nmcli("radio", "wifi", "on" if req["on"] else "off")
        return "Wi-Fi on" if req["on"] else "Wi-Fi off"
    if op == "join":
        return join(client, d, req)
    uid = req.get("uuid", "")
    p = client.get_connection_by_uuid(uid) if uid else None
    if not p or not p.get_setting_wireless():
        raise ActionError("Profile no longer available")
    current = d.get_active_connection()
    is_current = bool(current and current.get_uuid() == uid)
    if op == "connect":
        args = ["connection", "up", "uuid", uid, "ifname", name]
        if req.get("ap"):
            ap = d.get_access_point_by_path(req["ap"])
            if not ap or not ap.connection_valid(p):
                raise ActionError("Network changed · scan again")
            args.extend(["ap", ap.get_bssid()])
        nmcli(*args)
        return "Connected"
    if op == "disconnect" and is_current:
        nmcli("device", "disconnect", name)
        return "Disconnected"
    if op == "auto":
        nmcli(
            "connection",
            "modify",
            "uuid",
            uid,
            "connection.autoconnect",
            "yes" if req["on"] else "no",
        )
        return "Auto-join updated"
    if op == "forget" and not is_current:
        nmcli("connection", "delete", "uuid", uid)
        return "Profile removed"
    raise ActionError("Connection changed · try again")


if __name__ == "__main__":
    try:
        nm = NM.Client.new(None)
        if sys.argv[1] == "watch":
            watch(nm)
        elif sys.argv[1] == "action":
            output({"ok": True, "message": action(nm, json.loads(sys.stdin.readline()))})
    except ActionError as exc:
        output({"ok": False, "message": str(exc)})
    except (GLib.Error, ValueError, KeyError, subprocess.TimeoutExpired, OSError):
        output({"ok": False, "message": "NetworkManager unavailable or request failed"})
        sys.exit(1)
