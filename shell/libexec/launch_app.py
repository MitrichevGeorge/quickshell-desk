"""Start apps in Hyprland's current environment, outside the widgets' cgroup."""

import json
import os
import shlex
import sys

if __name__ == "__main__":
    argv = sys.argv[1:]
    if not argv:
        sys.exit(2)
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        os.execvp(argv[0], argv)
    # Quotes for both parsers. Never treat a search query as a command.
    command = json.dumps(shlex.join(argv), ensure_ascii=False)
    os.execlp("hyprctl", "hyprctl", "dispatch", f"hl.dsp.exec_cmd({command})")
