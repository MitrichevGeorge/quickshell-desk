"""Read local TCP_INFO for Xray. No payloads, endpoints or process logs are stored."""

import pwd
import socket
import struct
import time
from statistics import median

# Linux UAPI: inet_diag.h, sock_diag.h, tcp.h. NETLINK_SOCK_DIAG, not AF_PACKET.
DIAG = 4
BY_FAMILY = 20
TCP_DESTROY = 1 | 4  # IPv4 and IPv6 multicast groups
NL_HEADER = struct.Struct("=IHHII")
FAMILIES = (socket.AF_INET, socket.AF_INET6)
V6_LOCAL = bytes(15) + b"\x01"
V6_MAP = bytes(10) + b"\xff\xff"


def decode(msg, uid):
    """inet_diag_msg followed by aligned netlink attributes."""
    if len(msg) < 72 or struct.unpack_from("=I", msg, 64)[0] != uid:
        return None
    if msg[0] == socket.AF_INET:
        if msg[24] == 127:
            return None
    elif msg[0] == socket.AF_INET6:
        if msg[24:40] == V6_LOCAL or (msg[24:36] == V6_MAP and msg[36] == 127):
            return None
    else:
        return None
    pos = 72
    while pos + 4 <= len(msg):
        size, kind = struct.unpack_from("=HH", msg, pos)
        if size < 4 or pos + size > len(msg):
            break
        if kind == 2 and size >= 212:  # INET_DIAG_INFO / struct tcp_info
            base = pos + 4
            age_tx, _, age_rx = struct.unpack_from("=III", msg, base + 44)
            rtt = struct.unpack_from("=I", msg, base + 68)[0]
            rx = struct.unpack_from("=Q", msg, base + 128)[0]
            tx = struct.unpack_from("=Q", msg, base + 200)[0]
            cookie = struct.unpack_from("=Q", msg, 44)[0]
            return cookie, rx, tx, rtt, min(age_tx, age_rx)
        pos += (size + 3) & ~3
    return None


def records(data):
    pos = 0
    while pos + NL_HEADER.size <= len(data):
        size, kind, flags, seq, _ = NL_HEADER.unpack_from(data, pos)
        if size < NL_HEADER.size or pos + size > len(data) or flags & 16:
            raise OSError("Incomplete socket data")
        yield kind, seq, memoryview(data)[pos + NL_HEADER.size : pos + size]
        pos += (size + 3) & ~3


class Meter:
    def __init__(self):
        self.sock = None
        self.last = None
        self.previous = {}

    def reset(self):
        if self.sock is not None:
            self.sock.close()
        self.sock = None
        self.previous.clear()
        self.last = None

    def snapshot(self):
        if self.sock is None:
            self.uid = pwd.getpwnam("xray").pw_uid
            self.sock = socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, DIAG)
            self.sock.settimeout(0.18)
            self.sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 512 * 1024)
            self.sock.bind((0, TCP_DESTROY))
        live, closed = {}, {}
        for family in FAMILIES:
            # Exclude LISTEN, TIME_WAIT and SYN_RECV. Ask for TCP_INFO only.
            states = sum(1 << n for n in (1, 4, 5, 8, 9, 11))
            req = struct.pack("=BBBBI48x", family, socket.IPPROTO_TCP, 2, 0, states)
            self.sock.send(NL_HEADER.pack(16 + len(req), BY_FAMILY, 0x301, family, 0) + req)
            done = False
            while not done:
                data, peer = self.sock.recvfrom(262144)
                if peer[0] != 0:
                    continue
                for kind, seq, msg in records(data):
                    if kind in (2, 4):
                        raise OSError("Socket sample unavailable")
                    if kind == 3 and seq == family:
                        done = True
                    elif kind == BY_FAMILY:
                        # Linux may clear the UID on close. Accept these events
                        # only for cookies previously attributed to this Xray UID.
                        r = decode(msg, self.uid)
                        if not r and not seq and len(msg) >= 72:
                            cookie = struct.unpack_from("=Q", msg, 44)[0]
                            if cookie in self.previous or cookie in live:
                                r = decode(msg, 0)
                        if r:
                            (closed if seq == 0 else live)[r[0]] = r[1:]
        return live, closed

    def sample(self):
        try:
            live, closed = self.snapshot()
        except (OSError, KeyError, struct.error):
            self.reset()
            return {}
        return self.update(time.monotonic(), live, closed)

    def update(self, now, live, closed):
        elapsed = now - self.last if self.last is not None else 0
        self.last = now
        rx = tx = 0
        recent, active = [], []
        # A FIN event can arrive during a dump. Count the final counters only once.
        for cookie, (down, up, rtt, age) in (live | closed).items():
            before = self.previous.get(cookie, (0, 0))
            dr = max(0, down - before[0])
            dt = max(0, up - before[1])
            rx += dr
            tx += dt
            if rtt and age < 30000:
                recent.append(rtt)
                if elapsed and (dr or dt):
                    active.append(rtt)
        self.previous = {k: v[:2] for k, v in live.items() if k not in closed}
        ms = max(1, round(median(active or recent) / 1000)) if recent else None
        valid = 0.05 < elapsed < 5
        return {
            "rx": round(rx / elapsed) if valid else None,
            "tx": round(tx / elapsed) if valid else None,
            "rtt": ms,
        }
