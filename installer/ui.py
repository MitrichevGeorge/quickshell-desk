"""A two-step terminal installer. All writes happen after curses exits."""

import curses as c
import textwrap
from pathlib import Path

from plan import Plan

LILAC, MINT, ROSE, MUTED, INK, LIGHT, SELECT, SKY = range(1, 9)
OPTIONS = [
    ("files_only", "Files only", "Skip Hyprland and startup"),
    ("keys", "Shortcuts", "Keep occupied keys"),
    ("autostart", "Autostart", "On Hyprland login"),
    ("start", "Start now", "Verify Desk over IPC"),
    ("calendar", "Calendar feeds", "Private Python environment"),
    ("packages", "Missing tools", "Review system packages"),
]


def palette():
    if not c.has_colors():
        return
    c.start_color()
    c.use_default_colors()
    palette = (
        [141, 122, 211, 103, 235, 189, 225, 111] if c.COLORS >= 256 else [5, 2, 1, 6, 0, 7, 5, 4]
    )
    for i, fg in enumerate(palette, 1):
        c.init_pair(i, fg, (-1 if i != SELECT else (60 if c.COLORS >= 256 else 0)))


def painter(win, top, left, width):
    def put(row, x, text, tone=LIGHT, bold=False):
        style = c.color_pair(tone) if c.has_colors() else (c.A_REVERSE if tone == SELECT else 0)
        try:
            win.addnstr(
                top + row,
                left + x,
                text,
                width - x,
                style | (c.A_BOLD if bold else 0),
            )
        except c.error:
            pass

    return put


def show(win, opts):
    palette()
    try:
        c.curs_set(0)
    except c.error:
        pass
    c.set_escdelay(40)
    idx = offset = 0
    review = opts.uninstall
    plan = None
    while True:
        win.erase()
        h, w = win.getmaxyx()
        width = min(76, w - 4)
        height = min(26, h - 1)
        left = (w - width) // 2
        top = (h - height) // 2

        put = painter(win, top, left, width)

        if w < 52 or h < 18:
            win.addnstr(0, 0, "Resize to 52 × 18   q  Exit", max(0, w - 1))
            if win.getch() in (27, ord("q")):
                return
            continue
        put(0, 1, "◆  desk", LILAC, True)
        put(0, 11, "/  quickshell", MUTED)
        stage = "02   Review" if review else "01   Setup"
        put(0, width - len(stage) - 1, stage, SKY, True)
        put(1, 1, "─" * (width - 2), MUTED)
        if plan is None:
            put(3, 2, "Checking desktop…", MINT)
            win.refresh()
            plan = Plan(opts).inspect()
            continue
        blocked = bool(plan.errors)
        label = "Blocked" if blocked else ("Remove" if opts.uninstall else "Ready")
        detail = (
            plan.distro
            + "   /   "
            + ("Files only" if opts.files_only else ("Hyprland " + plan.version).strip())
        )
        put(2, 2, detail[: width - 15], LIGHT, True)
        put(
            2,
            width - 4 - len(label),
            "● " + label,
            ROSE if blocked or opts.uninstall else MINT,
            True,
        )
        put(height - 3, 1, "─" * (width - 2), MUTED)
        if review:
            rows = []
            for line in plan.summary():
                color = (
                    ROSE
                    if line in plan.errors
                    else (LILAC if line.startswith(("Install", "Remove", "Update")) else LIGHT)
                )
                rows.extend(
                    (s, color) for s in textwrap.wrap(line, width - 5, subsequent_indent="  ")
                )
            room = height - 8
            offset = max(0, min(offset, len(rows) - room))
            for n, (s, color) in enumerate(rows[offset : offset + room]):
                put(4 + n, 2, s, color)
            more = offset + room < len(rows)
            if more or offset:
                put(
                    height - 4,
                    2,
                    f"↑↓  {offset + 1}–{min(offset + room, len(rows))} / {len(rows)}",
                    MUTED,
                )
            confirm = "↓  More" if more else ("Resolve issues" if blocked else "y  " + plan.action)
            put(
                height - 2,
                2,
                confirm,
                ROSE if blocked or opts.uninstall else MINT,
                True,
            )
            put(
                height - 2,
                width - 23,
                "Esc  Back     q  Exit" if not opts.uninstall else "            q  Exit",
                MUTED,
            )
        else:
            stride = 2 if height >= 23 else 1
            for i, (name, title, help_text) in enumerate(OPTIONS):
                y = 4 + i * stride
                enabled = not (opts.files_only and name in ("keys", "autostart", "start"))
                on = enabled and getattr(opts, name)
                if i == idx:
                    put(y, 1, " " * (width - 2), SELECT)
                put(y, 2, "›" if i == idx else " ", SELECT if i == idx else LILAC, True)
                put(y, 5, "●" if on else "○", SELECT if i == idx else MINT if on else MUTED)
                put(
                    y,
                    8,
                    title,
                    SELECT if i == idx else (LIGHT if enabled else MUTED),
                    i == idx,
                )
                if name == "keys" and plan.skip:
                    help_text = f"{len(plan.skip)} in use · skipped"
                if name == "packages" and plan.install:
                    help_text = "Confirm with package manager"
                put(
                    y,
                    25,
                    (help_text if enabled else "—")[: width - 26],
                    MUTED if i != idx else SELECT,
                )
            y = height - 6
            count = len({tool for tools in plan.missing.values() for tool in tools})
            if y > 4 + 5 * stride:
                put(y, 2, f"Missing tools  {count}" if count else "Tools ready", SKY)
            info = (
                plan.errors[0]
                if blocked
                else str(plan.paths.target).replace(str(Path.home()) + "/", "~/", 1)
            )
            for i, line in enumerate(textwrap.wrap(info, width - 4)[:2]):
                put(height - 5 + i, 2, line, ROSE if blocked else MUTED)
            put(height - 2, 2, "↑↓  Move   Space  Toggle", MUTED)
            put(height - 2, width - 22, "↵  Review    q  Exit", LILAC, True)
        win.refresh()
        k = win.getch()
        if k in (ord("q"), 3) or (k == 27 and (not review or opts.uninstall)):
            return
        if review:
            if k in (27, c.KEY_BACKSPACE, 127) and not opts.uninstall:
                review = False
            elif k in (c.KEY_DOWN, ord("j"), c.KEY_NPAGE):
                offset += room if k == c.KEY_NPAGE else 1
            elif k in (c.KEY_UP, ord("k"), c.KEY_PPAGE):
                offset -= room if k == c.KEY_PPAGE else 1
            elif k == ord("y") and not blocked and not more:
                return plan
        elif k in (10, 13, c.KEY_ENTER):
            review = True
            offset = 0
        elif k in (c.KEY_UP, ord("k"), c.KEY_BTAB):
            idx = (idx - 1) % len(OPTIONS)
        elif k in (c.KEY_DOWN, ord("j"), 9):
            idx = (idx + 1) % len(OPTIONS)
        elif k == 32:
            name = OPTIONS[idx][0]
            if not (opts.files_only and name in ("keys", "autostart", "start")):
                setattr(opts, name, not getattr(opts, name))
                plan = None


def choose(opts):
    try:
        return c.wrapper(show, opts)
    except c.error:
        raise RuntimeError("Terminal unavailable · use --check or --apply") from None
