"""Read-only status for the System panel. No privileged SMART refresh."""

import json
import subprocess
import time

import dbus


def failures():
    units = []
    for scope in ("--system", "--user"):
        lines = subprocess.check_output(
            ["systemctl", scope, "--failed", "--plain", "--no-legend", "--no-pager"],
            text=True,
            timeout=3,
        )
        units.extend(line.split()[0] for line in lines.splitlines() if line.strip())
    return {"count": len(units), "units": units}


def disk():
    service = "org.freedesktop.UDisks2"
    iface = service + ".NVMe.Controller"
    bus = dbus.SystemBus()
    root = bus.get_object(service, "/org/freedesktop/UDisks2")
    objects = dbus.Interface(root, "org.freedesktop.DBus.ObjectManager").GetManagedObjects(
        timeout=3
    )
    path, data = next((p, o[iface]) for p, o in objects.items() if iface in o)
    if not data["SmartUpdated"]:
        return {}
    ctrl = dbus.Interface(bus.get_object(service, path), iface)
    attrs = ctrl.SmartGetAttributes({}, timeout=3)
    temp = int(data["SmartTemperature"])
    warnings = list(data["SmartCriticalWarning"])
    errors = int(attrs["media_errors"])
    used = int(attrs["percent_used"])
    age = max(0, int(time.time() - data["SmartUpdated"]) // 60)
    return {
        "wear": used,
        "temp": round(temp - 273.15) if temp else None,
        "alarm": bool(warnings or errors or used >= 100),
        "stale": age > 30,
        "details": f"NVMe SMART · {age} min ago\nMedia errors · {errors}\n"
        + ("Warnings · " + ", ".join(warnings) if warnings else "No critical warnings"),
    }


if __name__ == "__main__":
    result = {}
    for read in (failures, disk):
        try:
            result.update(read())
        except (
            OSError,
            ValueError,
            KeyError,
            StopIteration,
            subprocess.SubprocessError,
            dbus.DBusException,
        ):
            pass  # The panel shows unavailable metrics as dashes.
    print(json.dumps(result))
