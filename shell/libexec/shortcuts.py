"""List active bindings without exposing their command lines."""

import json
import re
import subprocess

MODS = [(64, "Super"), (4, "Ctrl"), (8, "Alt"), (1, "Shift")]


def rows(bindings):
    seen = set()
    for b in bindings:
        key = b.get("key") or (f"code:{b['keycode']}" if b.get("keycode") else "")
        if not key:
            continue
        keys = [name for mask, name in MODS if b["modmask"] & mask]
        keys.append(key.upper() if len(key) == 1 else key.removeprefix("XF86"))
        chord = " ".join(keys)
        dispatcher = re.sub(r"^HL\.Dispatcher\((.+)\)$", r"\1", b["dispatcher"])
        label = b.get("description") or dispatcher.replace("_", " ").capitalize()
        if b.get("submap"):
            label = f"{b['submap']} · {label}"
        if (chord, label) in seen:
            continue
        seen.add((chord, label))
        if key.startswith("XF86"):
            group = "Media"
        elif "workspace" in dispatcher:
            group = "Workspaces"
        elif "window" in dispatcher or dispatcher in ("focus", "move", "resize"):
            group = "Windows"
        elif dispatcher.startswith("exec") and not label.startswith("Desk · "):
            group = "Apps"
        else:
            group = "Desktop"
        yield {"keys": chord, "label": label, "group": group, "icon": ""}


if __name__ == "__main__":
    try:
        raw = subprocess.check_output(["hyprctl", "-j", "binds"], timeout=3)
        print(json.dumps(sorted(rows(json.loads(raw)), key=lambda r: r["group"])))
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        print("[]")
