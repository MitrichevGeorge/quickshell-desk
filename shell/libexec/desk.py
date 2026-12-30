import ipaddress
import json
import os
import re
import shutil
import subprocess as sp
import sys
import time
from pathlib import Path
from statistics import mean

try:
    import desk_proxy
except ImportError:
    desk_proxy = None

state = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "quickshell-desk"
colors = state / "filter.json"
rapl = Path("/sys/class/powercap/intel-rapl:0")
backlight = next(iter(sorted(Path("/sys/class/backlight").glob("*"))), None)
wg_device = os.getenv("DESK_WIREGUARD", "")
if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_.-]{0,14}", wg_device):
    wg_device = ""


def read(path):
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def number(path):
    s = read(path)
    return int(s) if s.isdigit() else None


def fields(path):
    return dict(line.split("=", 1) for line in read(path).splitlines() if "=" in line)


def run(*args, check=True):
    if not check and not shutil.which(args[0]):
        return ""
    return sp.run(
        args,
        capture_output=True,
        text=True,
        timeout=75 if args[0] == "pkexec" else 12,
        check=check,
    ).stdout.strip()


def privileged(program, *args):
    binary = Path("/usr/bin") / program
    if not binary.is_file():
        raise FileNotFoundError(program)
    return run("pkexec", str(binary), *args)


def unit_running(unit):
    return (
        shutil.which("systemctl")
        and run("systemctl", "--user", "is-active", unit, check=False) == "active"
    )


def settings():
    try:
        data = json.loads(read(colors))
    except ValueError:
        data = {}
    if not isinstance(data, dict) or not all(
        type(data.get(k, 0)) is int for k in ("TEMP", "GAMMA")
    ):
        data = {}
    return {
        "temp": max(1000, min(10000, int(data.get("TEMP", 6000)))),
        "gamma": max(5, min(100, int(data.get("GAMMA", 100)))),
    }


def active():
    return bool(unit_running("quickshell-desk-filter.service"))


def brightness():
    if not backlight or not shutil.which("brightnessctl"):
        return None
    return round(
        100 * (number(backlight / "brightness") or 0) / (number(backlight / "max_brightness") or 1)
    )


def fmt(n):
    for unit in ["B", "KiB", "MiB", "GiB", "TiB"]:
        if n < 1024 or unit == "TiB":
            return f"{n:.1f} {unit}"
        n /= 1024


def battery():
    dev = next(
        (
            p
            for p in sorted(Path("/sys/class/power_supply").glob("*"))
            if read(p / "type") == "Battery" and read(p / "scope") != "Device"
        ),
        None,
    )
    if dev is None:
        return {"status": "AC power", "cap": "—", "stats": []}
    data = fields(dev / "uevent")

    def val(k):
        return int(data.get("POWER_SUPPLY_" + k, "0")) / 1e6

    now, full, design, p, v = [
        val(k)
        for k in (
            "ENERGY_NOW",
            "ENERGY_FULL",
            "ENERGY_FULL_DESIGN",
            "POWER_NOW",
            "VOLTAGE_NOW",
        )
    ]
    if v and not full:
        now, full, design = (
            val(k) * v for k in ("CHARGE_NOW", "CHARGE_FULL", "CHARGE_FULL_DESIGN")
        )
    if not p and v:
        p = v * val("CURRENT_NOW")
    status = data.get("POWER_SUPPLY_STATUS", "")
    limit = number(dev / "charge_control_end_threshold")
    remain = {"Charging": full * (limit or 100) / 100 - now, "Discharging": now}.get(status, 0)
    minutes = int(60 * remain / p) if p else 0
    return {
        "cap": data.get("POWER_SUPPLY_CAPACITY", "—"),
        "status": {
            "Charging": "Charging",
            "Discharging": "On battery",
            "Full": "Full",
            "Not charging": "Plugged in",
        }.get(status, "—"),
        "eta": f"{minutes // 60}h {minutes % 60:02}m" if minutes > 0 else "",
        "stats": [
            f"{p:.1f} W",
            f"{p / v:.2f} A" if v else "—",
            f"{v:.2f} V",
            f"{now:.1f} Wh",
            f"{full / design:.0%}" if design else "—",
            data.get("POWER_SUPPLY_CYCLE_COUNT", "—"),
            f"{limit}%" if limit else "—",
            f"{full:.1f} / {design:.1f}",
        ],
    }


def watch():
    prev = {}
    last = 0
    while True:
        t = time.monotonic()
        current = {}

        def delta(k, n, current=current, prev=prev):
            current[k] = n
            return n - prev.get(k, n)

        cores = []
        for line in read(Path("/proc/stat")).splitlines():
            if not line.startswith("cpu") or line.startswith("cpu "):
                continue
            k, *parts = line.split()
            nums = list(map(int, parts[:8]))
            total = delta(k, sum(nums))
            idle = delta(k + "i", sum(nums[3:5]))
            cores.append(max(0, min(100, round(100 * (1 - idle / total)))) if total else 0)
        energy = number(rapl / "energy_uj")
        power = ""
        if energy is not None and t > last:
            diff = delta("energy", energy)
            if diff < 0:
                diff += number(rapl / "max_energy_range_uj") or 0
            if last and diff >= 0:
                power = f"  ·  {diff / 1e6 / (t - last):.1f} W"

        def traffic(iface, elapsed=t - last):
            out = []
            for key in ["rx_bytes", "tx_bytes"]:
                n = (
                    number(Path("/sys/class/net") / iface / "statistics" / key)
                    if iface and "/" not in iface
                    else None
                )
                if n is None:
                    out.append("—")
                else:
                    out.append(fmt(max(0, delta(iface + key, n)) / elapsed) + "/s   ·   " + fmt(n))
            return out

        wg = bool(
            wg_device and int(read(Path("/sys/class/net") / wg_device / "flags") or "0", 16) & 1
        )
        mins = int(time.clock_gettime(time.CLOCK_BOOTTIME)) // 60
        days, rem = divmod(mins, 1440)
        uptime = (f"{days}d " if days else "") + f"{rem // 60}h {rem % 60:02}m"
        result = dict(
            uptime=uptime,
            cores=cores,
            cpu=(str(round(mean(cores))) + "%" + power if cores and last else "…"),
            bat=battery(),
            lid=not unit_running("quickshell-desk-lid.service"),
            can_lid=bool(
                shutil.which("systemd-inhibit")
                and shutil.which("systemd-run")
                and Path("/proc/acpi/button/lid").is_dir()
            ),
            profile=run("powerprofilesctl", "get", check=False)
            if shutil.which("powerprofilesctl")
            else "",
            bright=brightness(),
            sun=active(),
            can_sun=bool(shutil.which("hyprsunset") and shutil.which("systemd-run")),
            **settings(),
            xray=desk_proxy.status() if desk_proxy else {"mode": "unavailable", "ready": False},
            wireguard=wg_device,
            wg=wg,
            tunnel=traffic(wg_device if wg else ""),
        )
        print(json.dumps(result), flush=True)
        interval = 1 if last else 0.32
        last, prev = t, current
        time.sleep(interval)


def action(k, v):
    if k == "profile" and v in ["balanced", "power-saver", "performance"]:
        run("powerprofilesctl", "set", v)
    elif k == "xray" and v in ("on", "off"):
        desk_proxy.change(v == "on")
        print(json.dumps(desk_proxy.status()))
    elif k == "xrayTest":
        print(desk_proxy.check())
    elif k == "wg" and wg_device and v in ["up", "down"]:
        privileged("wg-quick", v, wg_device)
    elif k == "ping" and wg_device:
        endpoint = privileged("wg", "show", wg_device, "endpoints").splitlines()[0].split()[1]
        host = str(ipaddress.ip_address(endpoint.rsplit(":", 1)[0].strip("[]")))
        print(run("ping", "-n", "-c", "3", "-W", "2", host).splitlines()[-1].split("/")[4] + " ms")
    elif k == "lid" and v in ["on", "off"]:
        if v == "on":
            run("systemctl", "--user", "stop", "quickshell-desk-lid.service")
        else:
            run(
                "systemd-run",
                "--user",
                "--collect",
                "--unit=quickshell-desk-lid",
                "--property=PartOf=graphical-session.target",
                "systemd-inhibit",
                "--what=handle-lid-switch",
                "--who=Desk",
                "--why=Keep display awake",
                "sleep",
                "infinity",
            )
    elif k == "bright" and backlight:
        run(
            str(Path(__file__).with_name("osd")),
            "brightness",
            str(max(1, min(100, int(v)))),
            "--readback",
        )
    elif k in ["gamma", "temp", "sun"]:
        config = settings()
        if k == "sun":
            if active():
                run("systemctl", "--user", "stop", "quickshell-desk-filter.service")
            else:
                if shutil.which("pgrep") and run(
                    "pgrep", "-u", str(os.getuid()), "-x", "hyprsunset", check=False
                ):
                    raise RuntimeError("Another filter is running")
                run(
                    "systemd-run",
                    "--user",
                    "--collect",
                    "--unit=quickshell-desk-filter",
                    "--property=PartOf=graphical-session.target",
                    "--property=Type=exec",
                    "hyprsunset",
                    "-g",
                    str(config["gamma"]),
                    "-t",
                    str(config["temp"]),
                )
                time.sleep(0.25)
                if not active():
                    raise RuntimeError("hyprsunset")
        else:
            config[k] = max(5, min(100, int(v))) if k == "gamma" else max(1000, min(10000, int(v)))
            if active():
                run(
                    "hyprctl",
                    "hyprsunset",
                    "temperature" if k == "temp" else "gamma",
                    str(config[k]),
                )
        state.mkdir(mode=0o700, parents=True, exist_ok=True)
        tmp = colors.with_suffix(".tmp")
        tmp.write_text(json.dumps({a.upper(): b for a, b in config.items()}))
        tmp.replace(colors)
    else:
        raise ValueError(k)


if __name__ == "__main__":
    os.environ["LC_ALL"] = "C.UTF-8"
    if sys.argv[1] == "watch":
        watch()
    else:
        action(*sys.argv[1:])
