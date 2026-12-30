"""Resolve optional tools against the distribution's configured repositories."""

import os
import platform
import shutil
import subprocess as sp
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
MANAGERS = {
    "arch": ("pacman", "-S", "--needed"),
    "debian": ("apt-get", "--no-remove", "install"),
    "fedora": ("dnf", "install"),
}
# Columns are Arch, Debian and Fedora. Empty entries need manual setup.
PACKAGES = {
    "QuickShell": ("quickshell",) * 3,
    "BlueZ": ("bluez",) * 3,
    "bluetoothctl": ("bluez-utils", "bluez", "bluez"),
    "avahi": ("avahi", "python3-avahi", "avahi-tools"),
    "Nerd Font": ("ttf-jetbrains-mono-nerd", "", ""),
    "Noto Sans": ("noto-fonts", "fonts-noto-core", "google-noto-sans-fonts"),
    "icons": ("papirus-icon-theme",) * 3,
    "wpctl": ("wireplumber",) * 3,
    "nmcli": ("networkmanager", "network-manager", "NetworkManager"),
    "NM": ("libnm", "gir1.2-nm-1.0", "NetworkManager-libnm"),
    "nm-connection-editor": (
        "nm-connection-editor",
        "network-manager-gnome",
        "nm-connection-editor",
    ),
    "gi": ("python-gobject", "python3-gi", "python3-gobject"),
    "cairo": ("python-cairo", "python3-cairo", "python3-cairo"),
    "Rsvg": ("librsvg", "gir1.2-rsvg-2.0", "librsvg2"),
    "gi.cairo": ("python-gobject", "python3-gi-cairo", "python3-gobject"),
    "dbus": ("python-dbus", "python3-dbus", "python3-dbus"),
    "aiohttp": ("python-aiohttp", "python3-aiohttp", "python3-aiohttp"),
    "wl-copy": ("wl-clipboard",) * 3,
    "ip": ("iproute2", "iproute2", "iproute"),
    "notify-send": ("libnotify", "libnotify-bin", "libnotify"),
    "xdg-open": ("xdg-utils",) * 3,
    "gtk-launch": ("gtk3", "libgtk-3-bin", "gtk3"),
    "powerprofilesctl": ("power-profiles-daemon",) * 3,
    "swaync-client": ("swaync", "sway-notification-center", "SwayNotificationCenter"),
    "venv": ("python", "python3-venv", "python3"),
}
GROUPS = {
    "Appearance": "Nerd Font|Noto Sans|icons",
    "Wi-Fi": "nmcli|gi|NM|iw|ip|nm-connection-editor|avahi",
    "Bluetooth": "BlueZ|bluetoothctl",
    "Audio": "wpctl|pavucontrol|playerctl",
    "Display": "brightnessctl|hyprsunset",
    "Power": "hyprlock|powerprofilesctl",
    "QR": "qrencode|wl-copy|gi|cairo|gi.cairo|Rsvg",
    "Network tests": "curl|aiohttp",
    "System": "dbus|notify-send",
    "Launcher": "xdg-open|gtk-launch|copyq|swaync-client",
}
CALENDAR = "import icalendar, recurring_ical_events"


def read(*cmd, timeout=5):
    try:
        p = sp.run(
            cmd,
            check=False,
            capture_output=True,
            timeout=timeout,
            text=True,
            errors="replace",
            env={**os.environ, "LC_ALL": "C"},
        )
        if p.returncode == 0:
            return p.stdout.strip()
    except (OSError, sp.TimeoutExpired):
        pass
    return None


def distribution():
    try:
        info = platform.freedesktop_os_release()
    except OSError:
        return "Linux", ""
    ids = {info["ID"], *info.get("ID_LIKE", "").split()}
    family = next(
        (name for name in MANAGERS if name in ids and shutil.which(MANAGERS[name][0])),
        "",
    )
    return info.get("NAME", "Linux"), family


def missing_tools(calendar):
    fonts = read("fc-list", "--format=%{family}\n") or ""
    ok = {
        "Nerd Font": "JetBrainsMono Nerd Font" in fonts,
        "Noto Sans": "Noto Sans" in fonts,
        "icons": Path("/usr/share/icons/Papirus").is_dir(),
        "BlueZ": any(
            Path(d, "bluetoothd").is_file()
            for d in ("/usr/lib/bluetooth", "/usr/libexec/bluetooth", "/usr/libexec", "/usr/sbin")
        )
        or bool(shutil.which("bluetoothctl")),
    }
    found = (read(sys.executable, "-IB", HERE / "modules.py") or "").splitlines()
    ok.update(
        {
            k: k in found
            for k in ("gi", "cairo", "gi.cairo", "dbus", "aiohttp", "NM", "Rsvg", "avahi")
        }
    )
    ok["venv"] = bool(shutil.which("uv")) or {"venv", "ensurepip"}.issubset(found)
    groups = GROUPS.copy()
    if not os.getenv("DESK_TERMINAL"):
        groups["Launcher"] += "|kitty"
    if calendar:
        groups["Calendar"] = "zenity|venv"
    return {
        group: tools
        for group, names in groups.items()
        if (tools := [k for k in names.split("|") if not (ok[k] if k in ok else shutil.which(k))])
    }


def package_names(family, tools):
    if not family:
        return []
    i = list(MANAGERS).index(family)
    return sorted({n for k in tools if (n := PACKAGES.get(k, (k,) * 3)[i])})


def available(family, names):
    if not names:
        return []
    if family == "arch":
        data = read("pacman", "-Slq", timeout=20) or ""
        return sorted(set(names).intersection(data.splitlines()))
    if family == "debian":
        data = read("apt-cache", "policy", *names, timeout=20) or ""
        return candidates(data, names)
    data = (
        read(
            "dnf",
            "-q",
            "--cacheonly",
            "repoquery",
            "--available",
            "--queryformat",
            "%{name}",
            *names,
            timeout=20,
        )
        or ""
    )
    return sorted(set(names).intersection(data.splitlines()))


def candidates(data, names):
    selected = []
    package = ""
    for line in data.splitlines():
        if line and not line.startswith(" "):
            package = line.rstrip(":").split(":")[0]
        if package in names and line.strip().startswith("Candidate:") and "(none)" not in line:
            selected.append(package)
    return sorted(set(selected))
