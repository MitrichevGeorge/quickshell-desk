"""Hyprland integration. Only the marked block belongs to Desk."""

import json
import os
import re
import shlex
import shutil
import subprocess as sp
import tempfile
import time
from pathlib import Path

from deps import read

BEGIN = "-- >>> quickshell-desk"
END = "-- <<< quickshell-desk"
MODS = {"SUPER": 64, "SHIFT": 1, "CTRL": 4, "ALT": 8}
KEYS = {
    "ALT + Space": ("Launcher", "toggle launcher", 65),
    "SUPER + bracketleft": ("System", "openPanel system", 34),
    "SUPER + bracketright": ("Display", "openPanel display", 35),
    "SUPER + CTRL + W": ("Wi-Fi", "toggle wifi", 25),
    "SUPER + CTRL + C": ("Calendar", "toggle calendar", 54),
    "SUPER + slash": ("Shortcuts", "toggle shortcuts", 61),
    "SUPER + SHIFT + P": ("Power", "toggle power", 33),
    "SUPER + P": ("Dismiss", "close", 33),
    "XF86KbdLightOnOff": ("Keyboard light", "keyboard toggle", 236),
    "XF86KbdBrightnessUp": ("Keyboard light up", "keyboard up", 238),
    "XF86KbdBrightnessDown": ("Keyboard light down", "keyboard down", 237),
    "XF86AudioRaiseVolume": ("Volume up", "volume up", 123),
    "XF86AudioLowerVolume": ("Volume down", "volume down", 122),
    "XF86AudioMute": ("Mute", "volume mute", 121),
    "XF86AudioMicMute": ("Microphone", "mic mute", 256),
    "XF86MonBrightnessUp": ("Brightness up", "brightness up", 233),
    "XF86MonBrightnessDown": ("Brightness down", "brightness down", 232),
}
RULES = """hl.window_rule({
    name = "quickshell-desk-launcher",
    match = { class = "^org[.]quickshell[.]desk[.]spotlight$", title = "^Desk Launcher$" },
    float = true, center = true, border_size = 0,
})
hl.layer_rule({
    name = "quickshell-desk-panels",
    match = { namespace = "^desk-(popup|wifi|shortcuts|nettools|qr)$" },
    blur = true, ignore_alpha = 0.5,
})
hl.layer_rule({
    name = "quickshell-desk-flyouts",
    match = { namespace = "^desk-(clock|osd)$" },
    blur = true, ignore_alpha = 0.5, animation = "slide top",
})"""


def query(name):
    data = read("hyprctl", "-j", name)
    if not data:
        raise RuntimeError(f"Hyprland did not return {name}")
    return json.loads(data)


def check_session(config):
    if not os.getenv("HYPRLAND_INSTANCE_SIGNATURE") or not shutil.which("Hyprland"):
        raise RuntimeError("Open a Hyprland session or use files only")
    version = query("version")["version"]
    if tuple(int(n) for n in re.findall(r"\d+", version)[:2]) < (0, 57):
        raise RuntimeError("Hyprland 0.57+ with Lua required")
    if any(str(line).strip() for line in query("configerrors")):
        raise RuntimeError("Fix Hyprland config errors first")
    if (
        not config.is_file()
        or config.is_symlink()
        or config.stat().st_nlink != 1
        or config.stat().st_uid != os.getuid()
    ):
        raise RuntimeError("Need a regular, user-owned hyprland.lua or use files only")
    pid = next(
        (
            w["pid"]
            for w in query("instances")
            if w["instance"] == os.environ["HYPRLAND_INSTANCE_SIGNATURE"]
        ),
        None,
    )
    if not pid:
        raise RuntimeError("Cannot identify active Hyprland session")
    args = Path(f"/proc/{int(pid)}/cmdline").read_bytes().split(b"\0")
    if any(a == b"-c" or a.startswith(b"--config") for a in args) or "configProvider: lua" not in (
        read("hyprctl", "systeminfo") or ""
    ):
        raise RuntimeError("Custom Hyprland config · use files only")
    return version


def busy(chord, bindings):
    *mods, key = chord.split(" + ")
    mask = sum(MODS[m] for m in mods)
    for b in bindings:
        if b.get("submap"):
            continue
        if b.get("modmask") not in (mask, 255) and not b.get("ignore_mods"):
            continue
        if b.get("key", "").lower() == key.lower() or b.get("keycode") == KEYS[chord][2]:
            return True
    return False


def build(path, qs, opts, bindings, old):
    if any(ord(c) < 32 for c in str(path)):
        raise RuntimeError("Unsupported character in config path")
    other = [
        b
        for b in bindings
        if not (
            b.get("description", "").startswith("Desk · ")
            and json.dumps(b["description"], ensure_ascii=False) in old
        )
    ]
    prefix = shlex.join([qs, "-p", str(path)])
    osd = shlex.quote(str(path / "libexec/osd"))
    lines = ["", BEGIN, RULES]
    if opts.autostart:
        cmd = shlex.join([qs, "-n", "-d", "-p", str(path)])
        lines.append(
            'hl.on("hyprland.start", function() hl.exec_cmd('
            + json.dumps(cmd, ensure_ascii=False)
            + ") end)"
        )
    skipped = []
    for chord, (label, action, _) in KEYS.items() if opts.keys else []:
        if busy(chord, other):
            skipped.append(chord)
            continue
        audio = action.split()[0] in ("volume", "mic", "brightness")
        cmd = f"{osd} {action}" if audio else f"{prefix} ipc call desk {action}"
        dispatch = f"hl.dsp.exec_cmd({json.dumps(cmd, ensure_ascii=False)})"
        if action in ("toggle launcher", "toggle power", "keyboard toggle"):
            name = "keyboard-light" if action == "keyboard toggle" else action.split()[1]
            dispatch = f'hl.dsp.global("desk:{name}")'
        flags = f'description = "Desk · {label}"'
        if audio and not action.endswith("mute"):
            flags += ", repeating = true"
        lines.append(f'hl.bind("{chord}", {dispatch}, {{ {flags} }})')
    return "\n".join(lines + [END, ""]), skipped


def validate(config, candidate):
    with tempfile.NamedTemporaryFile(dir=config.parent, suffix=".lua") as tmp:
        tmp.write(candidate)
        tmp.flush()
        result = sp.run(
            ["Hyprland", "--verify-config", "-c", tmp.name],
            check=False,
            capture_output=True,
            timeout=12,
        )
        if result.returncode:
            raise RuntimeError("Hyprland rejected the new config")


def reload_config():
    response = read("hyprctl", "reload", "config-only")
    if response is None or response.lower() != "ok":
        raise RuntimeError("Hyprland reload failed")
    time.sleep(0.25)
    if any(str(line).strip() for line in query("configerrors")):
        raise RuntimeError("Hyprland reported a config error")
