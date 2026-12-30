"""Private, in-memory QR preview and clipboard exports for QuickShell."""

import base64
import io
import json
import math
import re
import resource
import subprocess
import sys
from functools import lru_cache

import cairo
import gi

gi.require_version("Rsvg", "2.0")
from gi.repository import GLib, Rsvg

SIZES = (512, 1024, 2048)
SHAPES = ("Round", "Square", "Dots")
TYPES = {
    "png": "image/png",
    "svg": "image/svg+xml",
    "source": "text/plain;charset=utf-8",
}
LIMIT = 1663  # QR version 40, error correction Q, byte mode


@lru_cache(maxsize=1)
def matrix(content):
    data = content.encode("utf-8")
    if len(data) > LIMIT:
        raise ValueError("Text too long")
    raw = subprocess.run(
        [
            "qrencode",
            "-8",
            "-l",
            "Q",
            "-s",
            "1",
            "-m",
            "0",
            "-t",
            "ASCII",
            "-o",
            "-",
        ],
        input=data,
        capture_output=True,
        timeout=3,
        check=True,
    ).stdout
    rows = [line[::2] for line in raw.splitlines()]
    if not 21 <= len(rows) <= 177 or any(len(row) != len(rows) for row in rows):
        raise ValueError("Encoding failed")
    return rows


def path_for(rows, shape):
    """Use a ten-unit cell, with four clear cells on each edge."""
    n = len(rows)

    def dark(x, y):
        return 0 <= x < n and 0 <= y < n and rows[y][x] == 35

    parts = []
    for y, row in enumerate(rows):
        for x, value in enumerate(row):
            if value != 35 or (y < 7 and (x < 7 or x >= n - 7)) or (x < 7 and y >= n - 7):
                continue
            left, top = (x + 4) * 10, (y + 4) * 10
            if shape == "Square":
                if dark(x - 1, y):
                    continue
                end = x + 1
                while dark(end, y):
                    end += 1
                parts.append(f"M{left} {top}h{10 * (end - x)}v10H{left}Z")
            elif shape == "Dots":
                parts.append(f"M{left + 5} {top}.5a4.5 4.5 0 1 1 0 9a4.5 4.5 0 1 1 0-9Z")
            else:
                a, b, c, d = (
                    not dark(x, y - 1),
                    not dark(x + 1, y),
                    not dark(x, y + 1),
                    not dark(x - 1, y),
                )
                right, bottom = left + 10, top + 10
                parts.append(
                    f"M{left + (3 if a and d else 0)} {top}"
                    + (f"H{right - 3}q3 0 3 3" if a and b else f"H{right}")
                    + (f"V{bottom - 3}q0 3-3 3" if b and c else f"V{bottom}")
                    + (f"H{left + 3}q-3 0-3-3" if c and d else f"H{left}")
                    + (f"V{top + 3}q0-3 3-3" if d and a else "")
                    + "Z"
                )
    # Concentric contours with even-odd fill keep the finder rings transparent.
    for x, y in [(0, 0), (n - 7, 0), (0, n - 7)]:
        for i in range(3):
            u, v = (x + 4 + i) * 10, (y + 4 + i) * 10
            w = 70 - i * 20
            r = 0 if shape == "Square" else (16, 10, 7)[i]
            parts.append(
                f"M{u + r} {v}H{u + w - r}Q{u + w} {v} {u + w} {v + r}"
                f"V{v + w - r}Q{u + w} {v + w} {u + w - r} {v + w}"
                f"H{u + r}Q{u} {v + w} {u} {v + w - r}V{v + r}Q{u} {v} {u + r} {v}Z"
            )
    return "".join(parts)


@lru_cache(maxsize=1)
def artwork(text, shape):
    # Keep only the current geometry, for the lifetime of the open editor.
    if shape not in SHAPES:
        raise ValueError("Invalid settings")
    rows = matrix(text or "QuickShell QR preview")
    return 10 * (len(rows) + 8), path_for(rows, shape)


def gradient(angle):
    """Project the square onto a clockwise axis, with 0 degrees pointing right."""
    if type(angle) is not int or not 0 <= angle < 360:
        raise ValueError("Invalid direction")
    theta = math.radians(angle)
    x, y = math.cos(theta), math.sin(theta)
    reach = (abs(x) + abs(y)) * 50
    dx, dy = reach * x, reach * y
    return (
        f'<linearGradient id="qr" x1="{50 - dx:.5f}%" y1="{50 - dy:.5f}%" '
        f'x2="{50 + dx:.5f}%" y2="{50 + dy:.5f}%">'
    )


def vector(settings):
    size = settings["size"]
    if size not in SIZES:
        raise ValueError("Invalid size")
    colors, background = settings["inks"], settings["paper"]
    if len(colors) != 3 or not all(
        re.fullmatch(r"#[a-fA-F0-9]{6}", value) for value in (*colors, background)
    ):
        raise ValueError("Invalid colors")
    direction = gradient(settings["angle"])
    side, path = artwork(settings["text"], settings["shape"])
    paper = "" if settings["clear"] else f'<rect width="100%" height="100%" fill="{background}"/>'
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" viewBox="0 0 {side} {side}">'
        f"<defs>{direction}"
        f'<stop stop-color="{colors[0]}"/><stop offset="50%" stop-color="{colors[1]}"/>'
        f'<stop offset="100%" stop-color="{colors[2]}"/></linearGradient></defs>'
        f'{paper}<path fill="url(#qr)" fill-rule="evenodd" d="{path}"/></svg>'
    ).encode()


def raster(svg, side):
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, side, side)
    viewport = Rsvg.Rectangle()
    viewport.width = viewport.height = side
    Rsvg.Handle.new_from_data(svg).render_document(cairo.Context(surface), viewport)
    output = io.BytesIO()
    surface.write_to_png(output)
    return output.getvalue()


def copy(data, mime):
    subprocess.run(
        ["wl-copy", "--type", mime],
        input=data,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        timeout=4,
        check=True,
    )


def worker():
    current = None
    for line in sys.stdin:
        seq = None
        try:
            request = json.loads(line)
            seq = request["seq"]
            op = request["op"]
            if op == "preview":
                current = None
                # The UI draws the paper under the transparent ink. Neither
                # background nor export dimensions change the preview pixels.
                style = {k: request[k] for k in ("text", "shape", "inks", "angle")}
                style["paper"] = "#faf9ff"
                png = raster(vector(dict(style, clear=True, size=512)), 448)
                current = seq if request["text"] else None
                reply = {"image": base64.b64encode(png).decode("ascii")}
            elif current is not None and current == seq and op in TYPES:
                size = request["size"]
                svg = vector(dict(style, size=size, clear=request["clear"], paper=request["paper"]))
                copy(raster(svg, size) if op == "png" else svg, TYPES[op])
                reply = {"copied": op}
            else:
                reply = {"error": "Update the preview first"}
        except (
            ValueError,
            TypeError,
            KeyError,
            GLib.Error,
            cairo.Error,
            subprocess.SubprocessError,
            OSError,
        ):
            reply = {"error": "Could not copy" if current is not None else "Could not generate QR"}
        print(json.dumps({"seq": seq, **reply}), flush=True)


if __name__ == "__main__":
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    worker()
