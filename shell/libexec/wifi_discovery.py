"""Browse voluntary device announcements on a single Wi-Fi interface."""

import socket
from contextlib import ExitStack
from urllib.parse import urlsplit

SERVICES = {"http": 80, "https": 443, "ssh": 22, "telnet": 23}


def mdns_service(kind, port):
    for service, standard in SERVICES.items():
        if kind.lower() == f"_{service}._tcp" and port == standard:
            return service
    return ""


def location_host(location):
    # Read only the advertised endpoint. Do not fetch any description URLs.
    try:
        url = urlsplit(location)
        if not url.hostname or url.scheme not in ("http", "https") or url.username is not None:
            return None
        standard = url.port in (None, SERVICES[url.scheme])
        # A scoped IPv6 URL may include %25 plus the sender's interface.
        address = url.hostname.partition("%")[0] if ":" in url.hostname else url.hostname
        return "UPnP", "", address, url.scheme if standard else ""
    except ValueError:
        return None


def _mdns(index, hosts, sources, cleanup):
    try:
        import avahi
        import dbus
        from dbus.mainloop.glib import DBusGMainLoop
    except ImportError:
        return False

    try:
        bus = dbus.SystemBus(private=True, mainloop=DBusGMainLoop())
        cleanup.callback(bus.close)
        owner = bus.get_name_owner(avahi.DBUS_NAME)
    except dbus.DBusException:
        return False

    seen = set()
    flags = avahi.LOOKUP_USE_MULTICAST
    server = avahi.DBUS_INTERFACE_SERVER
    local = avahi.LOOKUP_RESULT_LOCAL | avahi.LOOKUP_RESULT_OUR_OWN

    def stop(*_):
        sources.discard("mDNS")

    def started():
        sources.add("mDNS")

    def prepare(kind, signature, args, handler, required=False):
        # Subscribe before Start so cached announcements cannot race the listener.
        def prepared(path):
            interface = avahi.DBUS_NAME + "." + kind
            bus.add_signal_receiver(handler, "ItemNew", interface, owner, path)
            bus.call_async(
                owner,
                path,
                interface,
                "Start",
                "",
                (),
                started if required else None,
                stop if required else None,
                timeout=1,
            )

        bus.call_async(
            owner,
            "/",
            server + "2",
            kind + "Prepare",
            signature,
            args,
            prepared,
            stop if required else lambda _: None,
            timeout=1,
        )

    def on_type(iface, _proto, kind, domain, _flags):
        key = (kind, domain)
        if iface != index or domain != "local" or key in seen:
            return
        seen.add(key)
        prepare(
            "ServiceBrowser",
            "iissu",
            (index, avahi.PROTO_UNSPEC, kind, domain, flags),
            on_service,
        )

    def on_service(iface, proto, name, kind, domain, source):
        key = (proto, name, kind, domain)
        if iface != index or domain != "local" or source & local or key in seen:
            return
        seen.add(key)
        # Only the advertised host is needed. Do not fetch TXT metadata.
        bus.call_async(
            owner,
            "/",
            server,
            "ResolveService",
            "iisssiu",
            (index, proto, name, kind, domain, proto, flags | avahi.LOOKUP_NO_TXT),
            on_host,
            lambda _: None,
            timeout=2,
        )

    def on_host(
        iface,
        _proto,
        _name,
        kind,
        _domain,
        host,
        _family,
        address,
        port,
        _txt,
        source,
    ):
        if iface == index and not source & local:
            hosts.add(("mDNS", str(host), str(address), mdns_service(kind, port)))

    prepare(
        "ServiceTypeBrowser",
        "iisu",
        (index, avahi.PROTO_UNSPEC, "local", flags),
        on_type,
        required=True,
    )
    return True


def _upnp(device, hosts, sources, cleanup):
    try:
        import gi

        gi.require_version("GSSDP", "1.6")
        from gi.repository import GSSDP, GLib
    except (ImportError, ValueError):
        return False

    def available(_browser, _id, locations):
        for location in locations:
            entry = location_host(location)
            if entry:
                hosts.add(entry)

    try:
        client = GSSDP.Client.new_full(device, None, 0, GSSDP.UDAVersion.VERSION_1_0)
        if not client or client.get_interface() != device:
            return False
        browser = GSSDP.ResourceBrowser.new(client, "upnp:rootdevice")
        browser.connect("resource-available", available)
        browser.set_mx(2)
        browser.set_active(True)
        cleanup.callback(browser.set_active, False)
        sources.add("UPnP")
        return True
    except GLib.Error:
        return False


def browse(device, window_ms=3200):
    from gi.repository import GLib

    hosts, sources = set(), set()
    index = socket.if_nametoindex(device)
    with ExitStack() as cleanup:
        mdns = _mdns(index, hosts, sources, cleanup)
        upnp = _upnp(device, hosts, sources, cleanup)
        if mdns or upnp:
            loop = GLib.MainLoop()
            GLib.timeout_add(window_ms, loop.quit)
            loop.run()
    return sorted(hosts), sorted(sources)
