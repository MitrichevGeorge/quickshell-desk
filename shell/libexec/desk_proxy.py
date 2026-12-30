"""Control the desktop proxy independently of the Xray service."""

import configparser
import json
import os
import pwd
import shutil
import subprocess as sp
import sys
import time
from pathlib import Path

from gi.repository import Gio, GLib

HOST = "127.0.0.1"
HTTP, SOCKS = 10809, 10880
PORTS = {"http": HTTP, "https": HTTP, "ftp": HTTP, "socks": SOCKS}
KIO = Path(os.getenv("XDG_CONFIG_HOME") or Path.home() / ".config") / "kioslaverc"
KDE = {
    proto + "Proxy": f"{'socks' if proto == 'socks' else 'http'}://{HOST}:{port}"
    for proto, port in PORTS.items()
}
SCHEMA = "org.gnome.system.proxy"


def ready():
    """Only enable routing to loopback listeners owned by the Xray account."""
    try:
        uid = str(pwd.getpwnam("xray").pw_uid)
        with open("/proc/net/tcp") as f:
            sockets = {
                fields[1]
                for line in f
                if len(fields := line.split()) > 7 and fields[3] == "0A" and fields[7] == uid
            }
        return all(f"0100007F:{p:04X}" in sockets for p in (HTTP, SOCKS))
    except (KeyError, OSError):
        return False


def profiles():
    schemas = Gio.SettingsSchemaSource.get_default()
    if (
        not schemas
        or not schemas.lookup(SCHEMA, True)
        or not all(shutil.which(c) for c in ("dconf", "kwriteconfig6"))
    ):
        raise OSError("Proxy settings unavailable")
    ctx = GLib.MainContext.default()
    while ctx.pending():
        ctx.iteration(False)
    g = Gio.Settings.new(SCHEMA)
    desktop = {
        "mode": g.get_string("mode"),
        "use-same-proxy": g.get_boolean("use-same-proxy"),
    }
    for proto in PORTS:
        settings = g.get_child(proto)
        desktop[proto] = (settings.get_string("host"), settings.get_int("port"))
    kp = configparser.ConfigParser(interpolation=None, strict=False)
    kp.optionxform = str
    kp.read(KIO)
    kde = kp["Proxy Settings"] if kp.has_section("Proxy Settings") else {}
    return desktop, {key: kde.get(key) for key in ["ProxyType", *KDE]}


def state(g, k):
    if g["mode"] == "none" and k["ProxyType"] in (None, "0"):
        return "off"
    if (
        g["mode"] == "manual"
        and k["ProxyType"] == "1"
        and not g["use-same-proxy"]
        and all(g[p] == (HOST, v) for p, v in PORTS.items())
        and all(k[p] == v for p, v in KDE.items())
    ):
        return "on"
    return "other"


def status():
    try:
        return {"mode": state(*profiles()), "ready": ready()}
    except (OSError, ValueError, configparser.Error, GLib.Error):
        return {"mode": "unavailable", "ready": False}


def desktop_write(g, k):
    data = (
        "[/]\nmode='" + g["mode"] + "'\nuse-same-proxy=" + str(g["use-same-proxy"]).lower() + "\n"
    )
    for p in PORTS:
        host, port = g[p]
        data += f"\n[{p}]\nhost={GLib.Variant('s', host).print_(False)}\nport={port}\n"
    sp.run(
        ["dconf", "load", "/system/proxy/"],
        input=data,
        text=True,
        check=True,
        timeout=4,
    )
    for key in [*KDE, "ProxyType"]:
        args = [
            "kwriteconfig6",
            "--file",
            str(KIO),
            "--group",
            "Proxy Settings",
            "--key",
            key,
        ]
        sp.run(
            args + (["--delete"] if k[key] is None else ["--notify", k[key]]),
            check=True,
            timeout=4,
        )


def session(on):
    # Only update new apps launched by the compositor. Never import into systemd.
    urls = {
        "http_proxy": f"http://{HOST}:{HTTP}",
        "https_proxy": f"http://{HOST}:{HTTP}",
        "all_proxy": f"socks5h://{HOST}:{SOCKS}",
        "no_proxy": "localhost,127.0.0.1,::1,10.0.0.0/8,172.16.0.0/12,192.168.0.0/16",
    }
    values = {name: v for k, v in urls.items() for name in (k, k.upper())}
    pairs = ",".join(f'{key}="{v}"' for key, v in values.items())
    # Keep explicit overrides set by other launchers.
    code = 'local keys=os.getenv("DESK_XRAY_KEYS") or ","; '
    code += "for k,v in pairs({" + pairs + "}) do local old=os.getenv(k) or ''; "
    if on:
        code += 'if old=="" then hl.env(k,v); keys=keys..k.."," end '
    else:
        code += 'if old==v and keys:find(","..k..",",1,true) then hl.env(k,"") end '
    code += 'end; hl.env("DESK_XRAY_KEYS",' + ("keys" if on else '""') + ")"
    result = sp.run(
        ["hyprctl", "eval", code],
        capture_output=True,
        check=True,
        text=True,
        timeout=3,
    )
    if result.stdout.strip() != "ok":
        raise RuntimeError("Hyprland did not apply proxy settings")


def change(on):
    g, k = profiles()
    old = state(g, k)
    if old == "other" or (
        on and (not ready() or Gio.Settings.new(SCHEMA + ".http").get_boolean("use-authentication"))
    ):
        raise RuntimeError("Another profile or Xray unavailable")
    target = dict(g)
    target_kde = dict(k)
    if on:
        target.update({p: (HOST, v) for p, v in PORTS.items()})
        target["use-same-proxy"] = False
        target_kde.update(KDE)
    target["mode"] = "manual" if on else "none"
    target_kde["ProxyType"] = "1" if on else "0"
    try:
        desktop_write(target, target_kde)
        if state(*profiles()) != ("on" if on else "off"):
            raise RuntimeError("Settings did not persist")
        session(on)
    except Exception:
        desktop_write(g, k)
        raise


def check():
    if not ready():
        raise RuntimeError("Xray not listening")
    elapsed = []
    for url in (f"http://{HOST}:{HTTP}", f"socks5h://{HOST}:{SOCKS}"):
        start = time.monotonic()
        result = sp.run(
            [
                "curl",
                "-q",
                "--proxy",
                url,
                "--noproxy",
                "",
                "--max-time",
                "5",
                "-sSf",
                "-o",
                "/dev/null",
                "-w",
                "%{response_code}",
                "https://example.com/",
            ],
            capture_output=True,
            timeout=6,
            check=True,
        )
        if result.stdout != b"200":
            raise RuntimeError("Unexpected HTTP status")
        elapsed.append(round(1000 * (time.monotonic() - start)))
    return f"HTTP {elapsed[0]} · SOCKS {elapsed[1]} ms"


if __name__ == "__main__":
    if sys.argv[1:] == ["restore"]:
        if status()["mode"] == "on":
            session(True)
    else:
        print(json.dumps(status()))
