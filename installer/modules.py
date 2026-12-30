"""Probe the exact interpreter used by the desktop helpers."""

from importlib import import_module

for name in ("gi", "cairo", "dbus", "avahi", "aiohttp", "venv", "ensurepip"):
    try:
        import_module(name)
    except (ImportError, OSError):
        continue
    print(name)

try:
    import gi
except ImportError:
    raise SystemExit

for name, version in (("NM", "1.0"), ("Rsvg", "2.0")):
    try:
        gi.require_version(name, version)
        import_module("gi.repository." + name)
    except (ImportError, ValueError, OSError):
        continue
    print(name)

try:
    gi.require_foreign("cairo")
    print("gi.cairo")
except ImportError:
    pass
