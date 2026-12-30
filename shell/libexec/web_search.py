"""Open a web address or search in the most recently focused Zen window."""

import json
import re
import shutil
import subprocess
import sys
from urllib.parse import quote_plus, urlsplit

ENGINES = {
    "Google": "https://www.google.com/search?q=",
    "Yandex": "https://yandex.ru/search/?text=",
    "DuckDuckGo": "https://duckduckgo.com/?q=",
}


def destination(engine, query):
    if engine != "Open":
        return ENGINES[engine] + quote_plus(query)
    parts = urlsplit(query)
    if (
        parts.scheme not in ("https", "http")
        or not parts.hostname
        or parts.username is not None
        or parts.port == 0
        or re.search(r"[\s\\\x00-\x1f\x7f]", query)
    ):
        raise ValueError("Invalid web address")
    return query


def focus_zen():
    result = subprocess.run(
        ["hyprctl", "-j", "clients"],
        capture_output=True,
        text=True,
        timeout=3,
        check=True,
    )
    windows = json.loads(result.stdout)
    candidates = [
        w
        for w in windows
        if w.get("class", "").lower() in ("zen", "zen-browser")
        and w.get("mapped")
        and not w.get("hidden")
        and w.get("title") != "Picture-in-Picture"
        and re.fullmatch(r"0x[0-9a-fA-F]+", w.get("address", ""))
    ]
    candidates.sort(key=lambda w: w.get("focusHistoryID", 1000000))
    if candidates:
        w = candidates[0]
        special = w.get("workspace", {}).get("name", "").startswith("special:")
        clear = (
            ""
            if special
            else "local m=hl.get_active_monitor(); if m and m.active_special_workspace then m:set_special_workspace(nil) end; "
        )
        focus = 'hl.dispatch(hl.dsp.focus({window="address:' + w["address"] + '"})); '
        subprocess.run(
            ["hyprctl", "eval", clear + focus],
            timeout=3,
            check=True,
            capture_output=True,
        )


def main(engine, query):
    url = destination(engine, query)
    if not shutil.which("zen-browser"):
        subprocess.Popen(
            ["xdg-open", url],
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return
    try:
        focus_zen()
    except (OSError, ValueError, subprocess.SubprocessError):
        # A window can disappear while focus changes. Still open the tab.
        pass
    # Keep the entire destination in one argument, outside the compositor's Lua.
    subprocess.Popen(
        ["zen-browser", "--new-tab", url],
        start_new_session=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


if __name__ == "__main__":
    try:
        main(*sys.argv[1:])
    except (OSError, ValueError, KeyError, RuntimeError, subprocess.SubprocessError):
        try:
            subprocess.run(
                [
                    "notify-send",
                    "--app-name=QuickShell",
                    "Web search",
                    "Could not open the browser",
                ],
                timeout=2,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            pass
        sys.exit(1)
