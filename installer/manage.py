"""Swap a complete shell tree and roll it back if verification fails."""

import fcntl
import json
import os
import shutil
import stat
import subprocess as sp
import sys
import tempfile
import time
from dataclasses import replace
from pathlib import Path

import deps
import hypr
from plan import Plan, inventory, ownership, toolset


def atomic(path, content, mode=0o600):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
        tmp = Path(out.name)
        try:
            out.write(content)
            out.flush()
            os.fchmod(out.fileno(), mode)
            os.fsync(out.fileno())
            tmp.replace(path)
        finally:
            tmp.unlink(missing_ok=True)


class Shell:
    def __init__(self, plan):
        self.binary = plan.qs
        self.path = plan.paths.target

    def running(self):
        return bool(
            self.binary
            and self.path.exists()
            and deps.read(
                self.binary,
                "-p",
                str(self.path),
                "ipc",
                "call",
                "desk",
                "status",
                timeout=2,
            )
        )

    def stop(self):
        if deps.read(self.binary, "-p", str(self.path), "kill") is None:
            raise RuntimeError("Cannot stop Desk")
        for _ in range(20):
            if not self.running():
                return
            time.sleep(0.1)
        raise RuntimeError("Desk still running")

    def start(self):
        if deps.read(self.binary, "-n", "-d", "-p", str(self.path), timeout=10) is None:
            raise RuntimeError("QuickShell failed to start")
        for _ in range(35):
            if self.running():
                return
            time.sleep(0.1)
        raise RuntimeError("No IPC response after startup")


def calendar(path):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.mkdir()
    try:
        py = path / "bin/python"
        if shutil.which("uv"):
            sp.run(["uv", "venv", "--no-project", "--python", sys.executable, path], check=True)
            installer = ["uv", "pip", "install", "--python", py]
        else:
            sp.run([sys.executable, "-Im", "venv", path], check=True)
            installer = [py, "-Im", "pip", "install", "--disable-pip-version-check"]
        sp.run(
            [*installer, "--only-binary=:all:", "-r", deps.HERE / "requirements-calendar.txt"],
            check=True,
        )
        if deps.read(py, "-IBc", deps.CALENDAR) is None:
            raise RuntimeError("Calendar import failed")
        (path / ".desk-calendar").touch()
    except BaseException:
        shutil.rmtree(path)
        raise


def transact(plan, stage):
    p, o = plan.paths, plan.opts
    shell = Shell(plan)
    old = stage / "previous"
    new = stage / "next"
    changed = plan.base != plan.new
    if not o.uninstall:
        shutil.copytree(deps.ROOT / "shell", new, symlinks=True)
        if inventory(new) != plan.files:
            raise RuntimeError("Checkout changed · review again")
    if changed:
        hypr.validate(p.lua, plan.new)
        mode = stat.S_IMODE(p.lua.stat().st_mode)
        backups = p.state / "backups"
        if backups.is_symlink():
            raise RuntimeError("Refusing backup symlink")
        backups.mkdir(exist_ok=True)
        backup = backups / f"hyprland-{time.time_ns()}.lua"
        atomic(backup, plan.base)
    manifest = json.dumps(
        {
            "schema": 1,
            "target": str(p.target),
            "block": plan.block,
            "files": plan.files,
        },
        sort_keys=True,
    ).encode()
    if ownership(p, o.uninstall) != plan.old or (changed and p.lua.read_bytes() != plan.base):
        raise RuntimeError("Configuration changed · review again")
    running = bool(plan.old and shell.running())
    if running and o.files_only and not o.uninstall:
        raise RuntimeError("Close Desk before a files-only update")
    started = installed = edited = stopped = False
    try:
        if running:
            shell.stop()
            stopped = True
        if plan.old:
            p.target.rename(old)
        if not o.uninstall:
            new.rename(p.target)
            installed = True
        if changed:
            if p.lua.read_bytes() != plan.base:
                raise RuntimeError("Hyprland config changed")
            atomic(p.lua, plan.new, mode)
            edited = True
            hypr.reload_config()
        if not o.uninstall and not o.files_only and (o.start or running):
            started = True
            shell.start()
        if o.uninstall:
            p.manifest.unlink()
        else:
            atomic(p.manifest, manifest)
    except BaseException as error:
        if started and shell.running():
            try:
                shell.stop()
            except RuntimeError:
                print("Check the Desk process", file=sys.stderr)
        if installed:
            p.target.rename(new)
        if old.exists():
            old.rename(p.target)
        if edited:
            if p.lua.read_bytes() != plan.new:
                raise RuntimeError(f"Concurrent Hyprland change · backup at {backup}") from error
            atomic(p.lua, plan.base, mode)
            hypr.reload_config()
        if stopped:
            shell.start()
        raise


def apply(plan):
    if plan.errors:
        raise RuntimeError(plan.errors[0])
    p = plan.paths
    oldmask = os.umask(0o077)
    p.state.mkdir(parents=True, exist_ok=True)
    lock = os.open(p.state, os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            raise RuntimeError("Another Desk installation is in progress") from None
        if ownership(p, plan.opts.uninstall) != plan.old:
            raise RuntimeError("Installation changed · review again")
        if plan.install:
            os.umask(oldmask)
            try:
                sp.run(plan.install, check=True)
            finally:
                os.umask(0o077)
            toolset.cache_clear()
            updated = Plan(replace(plan.opts, packages=False), p).inspect()
            if updated.errors:
                raise RuntimeError(updated.errors[0])
            if (updated.base, updated.new, updated.files, updated.old) != (
                plan.base,
                plan.new,
                plan.files,
                plan.old,
            ):
                raise RuntimeError("Plan changed after package setup · review again")
            plan = updated
        if plan.add_calendar:
            calendar(p.calendar)
        p.target.parent.mkdir(parents=True, exist_ok=True)
        stage = Path(tempfile.mkdtemp(prefix=".desk-", dir=p.target.parent))
        try:
            transact(plan, stage)
        except BaseException:
            if (stage / "previous").exists():
                print(f"Previous shell saved at {stage}", file=sys.stderr)
            else:
                shutil.rmtree(stage, ignore_errors=True)
            raise
        else:
            shutil.rmtree(stage, ignore_errors=True)
    finally:
        os.close(lock)
        os.umask(oldmask)
