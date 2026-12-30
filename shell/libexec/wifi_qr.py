"""Share one selected Wi-Fi profile through short-lived UI requests."""

import json
import re
import resource
import signal
import subprocess
import sys

import gi

gi.require_version("NM", "1.0")
from gi.repository import NM, GLib

SECURITY = NM.SETTING_WIRELESS_SECURITY_SETTING_NAME


class ShareError(Exception):
    pass


def escape(value):
    return re.sub(r'([\\;,":])', r"\\\1", value)


def payload(ssid, auth, password="", hidden=False):
    scheme = {"open": "nopass", "wpa-psk": "WPA", "sae": "SAE"}.get(auth)
    if not scheme:
        raise ShareError("unsupported")
    if not ssid or any(c in ssid + password for c in "\x00\r\n"):
        raise ShareError("unsupported")
    fields = [f"T:{scheme}", f"S:{escape(ssid)}"]
    if auth != "open":
        if not password:
            raise ShareError("locked")
        fields.append(f"P:{escape(password)}")
    if hidden:
        fields.append("H:true")
    return "WIFI:" + ";".join(fields) + ";;"


def encode(value):
    # Both pipes are private. Never pass the payload through argv or a file.
    try:
        raw = subprocess.run(
            [
                "qrencode",
                "-8",
                "-l",
                "Q",
                "-m",
                "0",
                "-s",
                "1",
                "-t",
                "ASCII",
                "-o",
                "-",
            ],
            input=value.encode("utf-8"),
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            check=True,
            timeout=3,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        raise ShareError("encoder") from None
    rows = [
        line[::2].decode("ascii").replace("#", "1").replace(" ", "0") for line in raw.splitlines()
    ]
    if not 21 <= len(rows) <= 177 or not all(
        len(row) == len(rows) and re.fullmatch("[01]+", row) for row in rows
    ):
        raise ShareError("encoder")
    return rows


def active_profile(client, iface, uuid):
    device = client.get_device_by_iface(iface)
    if (
        not uuid
        or not device
        or device.get_device_type() != NM.DeviceType.WIFI
        or device.get_state() != NM.DeviceState.ACTIVATED
    ):
        raise ShareError("changed")
    active = device.get_active_connection()
    if not active or active.get_uuid() != uuid:
        raise ShareError("changed")
    profile = active.get_connection()
    if not profile or not profile.get_visible() or profile.get_uuid() != uuid:
        raise ShareError("locked")
    wifi = profile.get_setting_wireless()
    ap = device.get_active_access_point()
    if not wifi or not wifi.get_ssid() or not ap or not ap.get_ssid():
        raise ShareError("changed")
    ssid = wifi.get_ssid().get_data()
    if ssid != ap.get_ssid().get_data():
        raise ShareError("changed")
    return profile, ssid, wifi.get_hidden()


def saved_profile(client, uuid):
    profile = client.get_connection_by_uuid(uuid) if uuid else None
    if not profile or not profile.get_visible() or profile.get_uuid() != uuid:
        raise ShareError("changed")
    if profile.get_connection_type() != NM.SETTING_WIRELESS_SETTING_NAME:
        raise ShareError("unsupported")
    wifi = profile.get_setting_wireless()
    if not wifi or not wifi.get_ssid() or wifi.get_mode() not in ("infrastructure", None):
        raise ShareError("unsupported")
    return profile, wifi.get_ssid().get_data(), wifi.get_hidden()


def selected_profile(client, iface, uuid):
    if iface is None:
        return saved_profile(client, uuid)
    return active_profile(client, iface, uuid)


def copy_password(password):
    # Keep credentials out of argv and ask clipboard managers to skip history.
    try:
        subprocess.run(
            ["wl-copy", "--sensitive", "--type", "text/plain;charset=utf-8"],
            input=password.encode("utf-8"),
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=3,
            check=True,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    return True


def respond(data):
    print(json.dumps(data), flush=True)


def serve(iface, uuid, ssid, rows, password):
    respond({"rows": rows, "protected": bool(password)})
    if not password:
        return
    # The page closes after 60s. Bound this pipe's lifetime independently.
    signal.alarm(65)
    for line in sys.stdin:
        if line not in ("show\n", "copy\n"):
            return
        if selected_profile(NM.Client.new(None), iface, uuid)[1] != ssid:
            raise ShareError("changed")
        if line == "copy\n":
            respond({"copied": copy_password(password)})
        else:
            respond({"password": password})


def share(iface, uuid, *, interactive=False):
    # NM.RemoteConnection needs its owning client alive during get_secrets().
    client = NM.Client.new(None)
    profile, raw, hidden = selected_profile(client, iface, uuid)
    try:
        ssid = raw.decode("utf-8")
    except UnicodeError:
        raise ShareError("unsupported") from None
    security = profile.get_setting_wireless_security()
    auth = security.get_key_mgmt() if security else "open"
    password = ""
    if auth in ("wpa-psk", "sae"):
        try:
            secrets = profile.get_secrets(SECURITY, None)
        except GLib.Error as error:
            if error.domain == GLib.quark_to_string(NM.client_error_quark()):
                raise ShareError("unavailable") from None
            raise ShareError("locked") from None
        if not secrets:
            raise ShareError("locked")
        password = secrets.unpack().get(SECURITY, {}).get(NM.SETTING_WIRELESS_SECURITY_PSK, "")
    rows = encode(payload(ssid, auth, password, hidden))
    # A permission prompt may have outlived the active connection.
    if selected_profile(NM.Client.new(None), iface, uuid)[1] != raw:
        raise ShareError("changed")
    if interactive:
        serve(iface, uuid, raw, rows, password)
        return None
    return rows


def main():
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    try:
        if sys.argv[3:] == ["--saved-controls"]:
            rows = share(None, sys.argv[2], interactive=True)
        else:
            rows = share(*sys.argv[1:3], interactive=sys.argv[3:] == ["--controls"])
        return {"rows": rows} if rows is not None else None
    except ShareError as error:
        return {"error": error.args[0]}
    except (GLib.Error, ValueError, TypeError, OSError, RuntimeError, AttributeError):
        # Never log network names, settings, or errors containing secrets.
        return {"error": "unavailable"}


if __name__ == "__main__":
    result = main()
    if result is not None:
        respond(result)
