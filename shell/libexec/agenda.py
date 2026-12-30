"""Read-only Google Calendar feeds. Keep URLs and caches out of the QML tree."""

import datetime as dt
import fcntl
import json
import os
import re
import subprocess as sp
import sys
import tempfile
import time
from pathlib import Path
from urllib import parse, request
from urllib.error import URLError

try:
    import icalendar
    import recurring_ical_events
except ImportError:
    if "setup" in sys.argv:
        sp.run(["notify-send", "Desk", "Install the calendar option to add a feed"], check=False)
    print(
        json.dumps(
            {"month": sys.argv[1] if len(sys.argv) > 1 else "", "connected": False, "events": {}}
        )
    )
    sys.exit(0)

os.umask(0o077)
ROOT = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "desk-agenda"
ROOT.mkdir(exist_ok=True, parents=True, mode=0o700)
SOURCES = ROOT / "feeds.json"
LIMIT = 16 * 1024 * 1024
TTL = 900
SETTINGS = "https://calendar.google.com/calendar/u/0/r/settings"
COLORS = ["#92e6cd", "#c8b7ff", "#ffcb92", "#93c8ff", "#ffa0ad"]


def save(path, data):
    with tempfile.NamedTemporaryFile(dir=ROOT, delete=False) as out:
        out.write(data)
    os.replace(out.name, path)


def sources():
    return json.loads(SOURCES.read_text()) if SOURCES.exists() else []


def valid(url):
    p = parse.urlsplit(url)
    return (
        p.scheme == "https"
        and p.netloc == "calendar.google.com"
        and not p.query
        and not p.fragment
        and bool(
            re.fullmatch(
                r"/calendar/ical/[^/\s]+/(?:private-[a-zA-Z0-9_-]+|public)/basic\.ics",
                p.path,
            )
        )
    )


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def download(url):
    if not valid(url):
        raise ValueError()
    req = request.Request(
        url, headers={"Accept": "text/calendar", "User-Agent": "Quickshell-Agenda/1.0"}
    )
    with request.build_opener(NoRedirect).open(req, timeout=12) as res:
        data = res.read(LIMIT + 1)
    if len(data) > LIMIT or not data.strip().startswith(b"BEGIN:VCALENDAR"):
        raise ValueError()
    cal = icalendar.Calendar.from_ical(data)
    # The cache only needs scheduling data, titles and colours.
    for event in cal.walk("VEVENT"):
        for key in list(event.keys()):
            if key not in {
                "DTSTART",
                "DTEND",
                "DURATION",
                "UID",
                "RRULE",
                "EXRULE",
                "RDATE",
                "EXDATE",
                "RECURRENCE-ID",
                "SUMMARY",
                "STATUS",
                "SEQUENCE",
                "DTSTAMP",
                "LAST-MODIFIED",
                "TRANSP",
            }:
                del event[key]
        event.subcomponents = []
    return cal.to_ical()


def setup():
    with (ROOT / "setup.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        add_feed()


def add_feed():
    sp.Popen(["xdg-open", SETTINGS], stdout=sp.DEVNULL, stderr=sp.DEVNULL)
    message = "Select your calendar → Integrate calendar.\nPaste the secret iCal address here. The link stays on this device."
    while True:
        prompt = sp.run(
            check=False,
            args=[
                "zenity",
                "--entry",
                "--hide-text",
                "--title=Quickshell · Google Calendar",
                "--width=460",
                "--ok-label=Connect",
                "--text=" + message,
            ],
            capture_output=True,
            text=True,
        )
        if prompt.returncode:
            return
        url = prompt.stdout.strip()
        if not valid(url):
            message = "Use the iCal address ending in /basic.ics from calendar.google.com.\nNo need to make your calendar public."
            continue
        try:
            data = download(url)
        except (URLError, OSError, ValueError, TypeError):
            message = "Could not read the calendar. Check the link and network, then retry."
            continue
        with (ROOT / "feeds.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            feeds = sources()
            ident = parse.urlsplit(url).path.split("/")[3]
            index = next(
                (i for i, u in enumerate(feeds) if parse.urlsplit(u).path.split("/")[3] == ident),
                len(feeds),
            )
            if index == len(feeds):
                feeds.append(url)
            else:
                feeds[index] = url
            save(ROOT / f"{index}.ics", data)
            save(SOURCES, json.dumps(feeds).encode())
        sp.run(["notify-send", "Quickshell", "Google Calendar connected"], check=False)
        return


DAY = dt.timedelta(days=1)


def window(month):
    first = dt.date.fromisoformat(month + "-01")
    start = first - DAY * first.weekday()
    return start, start + 42 * DAY


def local(value):
    if not isinstance(value, dt.datetime):
        return value
    return value.astimezone().replace(tzinfo=None)


def expand(data, month, color):
    start, stop = window(month)
    cal = icalendar.Calendar.from_ical(data)
    events = recurring_ical_events.of(cal).between(start - 2 * DAY, stop + 2 * DAY)
    for event in events:
        if str(event.get("STATUS", "")).upper() == "CANCELLED":
            continue
        try:
            a = local(event.start)
            b = local(event.end)
        except (ValueError, TypeError, AttributeError, KeyError):
            continue
        timed = isinstance(a, dt.datetime)
        first = a.date() if timed else a
        if timed:
            last = max(first, (b - dt.timedelta(microseconds=1)).date())
        else:
            last = max(first, b - DAY)
        day = max(first, start)
        title = " ".join(str(event.get("SUMMARY") or "Busy").split())[:256]
        while day <= last and day < stop:
            if not timed:
                label = "All day"
            else:
                start_label = a.strftime("%H:%M") if day == first else "00:00"
                end_label = b.strftime("%H:%M") if day == b.date() else "24:00"
                label = start_label + (" – " + end_label if b > a else "")
            yield (
                day.isoformat(),
                {"title": title, "time": label, "allDay": not timed, "color": color},
            )
            day += DAY


def agenda(month, force):
    window(month)
    feeds = sources()

    def report(updating=False, failed=False):
        result = {}
        for i in range(len(feeds)):
            try:
                for day, event in expand(
                    (ROOT / f"{i}.ics").read_bytes(), month, COLORS[i % len(COLORS)]
                ):
                    result.setdefault(day, []).append(event)
            except Exception:  # noqa: BLE001 - malformed feeds must not expose private details
                failed = True
        for entries in result.values():
            entries.sort(key=lambda e: (not e["allDay"], e["time"], e["title"]))
        print(
            json.dumps(
                {
                    "month": month,
                    "connected": bool(feeds),
                    "events": result,
                    "updating": updating,
                    "failed": failed,
                },
                ensure_ascii=False,
            ),
            flush=True,
        )

    stale = [
        i
        for i in range(len(feeds))
        if force
        or not (ROOT / f"{i}.ics").exists()
        or time.time() - (ROOT / f"{i}.ics").stat().st_mtime > TTL
    ]
    report(bool(stale))
    if not stale:
        return
    failed = False
    for i in stale:
        try:
            data = download(feeds[i])
            # Do not replace a working offline snapshot with an invalid feed.
            list(expand(data, month, COLORS[0]))
            if sources()[i] == feeds[i]:
                save(ROOT / f"{i}.ics", data)
        except Exception:  # noqa: BLE001 - malformed feeds must not expose private details
            failed = True
    report(failed=failed)


if __name__ == "__main__":
    try:
        if sys.argv[1] == "setup":
            setup()
        else:
            agenda(sys.argv[1], "--refresh" in sys.argv)
    except Exception:  # noqa: BLE001 - malformed feeds must not expose private details
        # Never pass feed URLs or private event fields to desktop logs.
        sys.exit(1)
