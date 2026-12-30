"""Per-run routes for the two QuickShell diagnostics."""

import argparse
import socket

HTTP = ("127.0.0.1", 10809)
PROXY = f"http://{HTTP[0]}:{HTTP[1]}"


def routes():
    parser = argparse.ArgumentParser()
    parser.add_argument("route", nargs="?", default="Direct", choices=["Direct", "Xray", "Compare"])
    route = parser.parse_args().route
    return ["Direct", "Xray"] if route == "Compare" else [route]


def available():
    try:
        with socket.create_connection(HTTP, timeout=1):
            return True
    except OSError:
        return False
