"""Read-only inventory shared by the terminal UI and command line."""

import hashlib
import json
import os
import re
import shutil
import stat
import sys
from dataclasses import dataclass, field
from functools import lru_cache
from pathlib import Path

import deps
import hypr
from deps import HERE, ROOT, read


def xdg(name, default):
    path = Path(os.getenv(name) or Path.home() / default)
    if not path.is_absolute() or ".." in path.parts:
        raise RuntimeError(f"Invalid {name}")
    return path


@dataclass
class Paths:
    config: Path = field(default_factory=lambda: xdg("XDG_CONFIG_HOME", ".config"))
    state: Path = field(
        default_factory=lambda: xdg("XDG_STATE_HOME", ".local/state") / "quickshell-desk"
    )
    data: Path = field(
        default_factory=lambda: xdg("XDG_DATA_HOME", ".local/share") / "quickshell-desk"
    )

    @property
    def target(self):
        return self.config / "quickshell/desk"

    @property
    def lua(self):
        return self.config / "hypr/hyprland.lua"

    @property
    def manifest(self):
        return self.state / "install.json"

    @property
    def calendar(self):
        return self.data / "calendar"


@dataclass
class Options:
    uninstall: bool = False
    files_only: bool = False
    keys: bool = True
    autostart: bool = True
    start: bool = True
    packages: bool = False
    calendar: bool = False


def inventory(root):
    result = {}
    if root.is_symlink() or not root.is_dir():
        raise RuntimeError(f"Unsafe directory · {root}")
    for path in sorted(root.rglob("*")):
        if path.is_symlink() or not (path.is_dir() or path.is_file()):
            raise RuntimeError(f"Unexpected link or device · {path.name}")
        name = path.relative_to(root).as_posix()
        result[name] = (
            "dir"
            if path.is_dir()
            else [
                stat.S_IMODE(path.stat().st_mode),
                hashlib.sha256(path.read_bytes()).hexdigest(),
            ]
        )
    return result


def source():
    files = inventory(ROOT / "shell")
    for name, value in files.items():
        valid = re.fullmatch(
            r"[\w-]+\.(qml|js)|assets/yandex-search\.png|libexec/([\w-]+\.py|osd|power-action|calendar-python)|libexec|assets",
            name,
        )
        if not valid or (value != "dir" and value[0] & 0o7000):
            raise RuntimeError(f"Unexpected source · {name}")
    if not {"shell.qml", "libexec/desk.py", "libexec/osd"} <= files.keys():
        raise RuntimeError("Incomplete checkout")
    return files


def ownership(p, removing):
    for path in (p.state, p.target.parent, p.target, p.manifest):
        if path.is_symlink():
            raise RuntimeError(f"Refusing symlink · {path}")
    if p.state.exists() and (
        p.state.stat().st_uid != os.getuid() or p.state.stat().st_mode & 0o077
    ):
        raise RuntimeError(f"Need private state directory · {p.state}")
    if not p.manifest.exists():
        if p.target.exists():
            raise RuntimeError(f"Unmanaged directory · {p.target}")
        if removing:
            raise RuntimeError("No managed installation")
        return {}
    old = json.loads(p.manifest.read_bytes())
    if (
        not isinstance(old, dict)
        or old.get("schema") != 1
        or old.get("target") != str(p.target)
        or not isinstance(old.get("block"), str)
    ):
        raise RuntimeError("Invalid manifest or changed XDG paths")
    if inventory(p.target) != old.get("files"):
        raise RuntimeError("Installed files changed · move local edits before proceeding")
    return old


def qs_binary():
    for binary in ("qs", "quickshell"):
        if shutil.which(binary) and "quickshell" in (read(binary, "--version") or "").lower():
            return binary
    return ""


@lru_cache(maxsize=2)
def modules(qs):
    return read(qs, "-p", str(HERE / "probe.qml"), timeout=6) is not None


@lru_cache(maxsize=2)
def toolset(calendar):
    return deps.missing_tools(calendar)


@lru_cache(maxsize=8)
def packages(family, tools):
    return deps.available(family, deps.package_names(family, tools))


@dataclass
class Plan:
    opts: Options
    paths: Paths = field(default_factory=Paths)
    old: dict = field(default_factory=dict)
    files: dict = field(default_factory=dict)
    errors: list = field(default_factory=list)
    missing: dict = field(default_factory=dict)
    skip: list = field(default_factory=list)
    install: list = field(default_factory=list)
    base: bytes = b""
    new: bytes = b""
    block: str = ""
    qs: str = ""
    version: str = ""
    distro: str = ""
    add_calendar: bool = False

    @property
    def action(self):
        return "Remove" if self.opts.uninstall else ("Update" if self.old else "Install")

    def inspect(self):
        p, o = self.paths, self.opts
        self.distro, family = deps.distribution()
        if sys.platform != "linux" or os.geteuid() == 0:
            self.errors.append("Run as your desktop user on Linux")
            return self
        try:
            self.old = ownership(p, o.uninstall)
        except (ValueError, RuntimeError, OSError) as exc:
            self.errors.append(str(exc))
        previous = self.old.get("block", "")
        destinations = [p.state, p.target.parent]
        if o.calendar:
            destinations.append(p.data)
        if previous or (not o.files_only and not o.uninstall):
            destinations.append(p.lua.parent)
        for folder in destinations:
            base = next((f for f in (folder, *folder.parents) if f.exists()), None)
            if not base or not base.is_dir() or not os.access(base, os.W_OK | os.X_OK):
                self.errors.append(f"Cannot write · {folder}")
        self.qs = qs_binary()
        if not o.uninstall:
            self.files = source()
            if not self.errors:
                base = (
                    next(f for f in p.target.parent.parents if f.exists())
                    if not p.target.parent.exists()
                    else p.target.parent
                )
                if (
                    shutil.disk_usage(base).free
                    < sum((ROOT / "shell" / n).stat().st_size for n in self.files) + 1024**2
                ):
                    self.errors.append("Too little space for staging")
            self.missing = toolset(o.calendar).copy()
            if o.calendar:
                if p.calendar.is_symlink() or p.data.is_symlink():
                    self.errors.append("Refusing calendar symlink")
                elif p.calendar.exists():
                    if (
                        not (p.calendar / ".desk-calendar").is_file()
                        or read(p.calendar / "bin/python", "-IBc", deps.CALENDAR) is None
                    ):
                        self.errors.append("Existing calendar environment is unusable")
                elif read(sys.executable, "-IBc", deps.CALENDAR) is None:
                    self.add_calendar = True
            if not self.qs:
                self.missing["Shell"] = ["QuickShell"]
            if o.packages:
                if not family:
                    self.errors.append("No supported package manager · install tools manually")
                else:
                    names = packages(
                        family,
                        tuple(sorted({t for ts in self.missing.values() for t in ts})),
                    )
                    if names:
                        if not shutil.which("sudo"):
                            self.errors.append("No sudo · install packages manually")
                        self.install = ["sudo", *deps.MANAGERS[family], *names]
            if not self.qs and "quickshell" not in self.install:
                self.errors.append(
                    "QuickShell not found · install a build with Bluetooth and PipeWire"
                )
            if (
                self.add_calendar
                and "venv" in self.missing.get("Calendar", [])
                and not self.install
            ):
                self.errors.append("Calendar requires Python venv and ensurepip")
            if not o.files_only:
                if not os.getenv("WAYLAND_DISPLAY"):
                    self.errors.append("No Wayland display")
                elif self.qs and not modules(self.qs):
                    self.errors.append(
                        "QuickShell module check failed · verify Qt, PipeWire and Bluetooth"
                    )
            if o.files_only and previous:
                self.errors.append("Managed Hyprland block present · update in full mode")
        if previous or (not o.files_only and not o.uninstall):
            self.integration(previous)
        return self

    def integration(self, previous):
        p, o = self.paths, self.opts
        try:
            self.version = hypr.check_session(p.lua)
            self.base = p.lua.read_bytes()
            if previous and self.base.count(previous.encode()) != 1:
                raise RuntimeError("Managed Hyprland block was edited")
            plain = self.base.replace(previous.encode(), b"", 1) if previous else self.base
            if any(marker.encode() in plain for marker in (hypr.BEGIN, hypr.END)):
                raise RuntimeError("Unmanaged Desk block in hyprland.lua")
            if not o.uninstall:
                if not self.old and any(
                    b["name"].startswith("desk:") for b in hypr.query("globalshortcuts")
                ):
                    raise RuntimeError("Another Desk shell is active")
                self.block, self.skip = hypr.build(
                    p.target, self.qs or "qs", o, hypr.query("binds"), previous
                )
            self.new = plain + self.block.encode()
        except (OSError, ValueError, RuntimeError, KeyError, TypeError) as exc:
            self.errors.append(str(exc))

    def summary(self):
        yield f"{self.action}  {self.paths.target}"
        if self.new != self.base:
            yield f"Edit  {self.paths.lua}"
            yield f"Backup  {self.paths.state}/backups"
        if self.block:
            yield f"Shortcuts  {self.block.count('hl.bind(')}   ·   Autostart  {'on' if self.opts.autostart else 'off'}"
        if self.install:
            yield " ".join(self.install)
        if self.add_calendar:
            yield f"Calendar  {self.paths.calendar}"
        if self.skip:
            yield "In use  " + ", ".join(self.skip)
        for group, items in self.missing.items():
            yield group + "  ·  " + ", ".join(items)
        if self.opts.uninstall:
            yield "Keep packages, settings and calendar data"
        yield from self.errors
