import argparse
import os
import subprocess
import sys

from manage import apply
from plan import Options, Plan


def main():
    parser = argparse.ArgumentParser(prog="./install", description="QuickShell Desk for Hyprland")
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--check", "--plan", action="store_true", help="show changes and exit")
    action.add_argument("--apply", action="store_true", help="apply without opening the TUI")
    parser.add_argument(
        "--uninstall", action="store_true", help="remove managed files and bindings"
    )
    parser.add_argument(
        "--files-only", action="store_true", help="skip desktop integration and startup"
    )
    parser.add_argument("--no-keys", dest="keys", action="store_false")
    parser.add_argument("--no-autostart", dest="autostart", action="store_false")
    parser.add_argument("--no-start", dest="start", action="store_false")
    parser.add_argument(
        "--packages",
        action="store_true",
        help="request available tools from the system package manager",
    )
    parser.add_argument(
        "--calendar",
        action="store_true",
        help="enable iCal feeds in a private environment",
    )
    args = vars(parser.parse_args())
    check = args.pop("check")
    commit = args.pop("apply")
    opts = Options(**args)
    if opts.uninstall and (opts.packages or opts.calendar):
        parser.error("Cannot install dependencies during removal")
    interactive = sys.stdin.isatty() and sys.stdout.isatty() and os.getenv("TERM", "dumb") != "dumb"
    if interactive and not (check or commit):
        try:
            import ui
        except ImportError:
            print("No curses · use --check or --apply", file=sys.stderr)
            return 1
        plan = ui.choose(opts)
        if plan is None:
            return 0
    else:
        plan = Plan(opts).inspect()
        print("\n".join(plan.summary()), flush=True)
        if plan.errors or not commit:
            return int(bool(plan.errors))
    apply(plan)
    print(
        {"Install": "Installed", "Update": "Updated", "Remove": "Removed"}[plan.action]
        + " · QuickShell Desk"
    )
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Desk · {error}", file=sys.stderr)
        sys.exit(1)
