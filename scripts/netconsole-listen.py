#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Laptop side of the phone's netconsole (dev images: /usr/share/lpl/netconsole.sh on the
# phone): receives the kernel log over the USB network (UDP 6666, also the link's
# broadcast) and writes each line with the laptop's time and the sender to
# out/netconsole/<start time>.log (latest.log points to it), written through at once so
# nothing is lost when the phone goes. Keeps listening across the phone's reboots and
# replugs; Ctrl+C ends it.   make netconsole   (runbook: docs/flashing-oneplus6.md)
# Python stdlib only. Options for tests: --count N / --idle S end it after N datagrams /
# S seconds without one.
import argparse
import datetime
import os
import signal
import socket
import sys


def main():
    ap = argparse.ArgumentParser(description="receive the phone's netconsole")
    ap.add_argument("--port", type=int, default=6666)
    ap.add_argument("--bind", default="", help="address to listen on (default: all)")
    ap.add_argument("--out", default="out/netconsole", help="folder for the logs")
    ap.add_argument("--count", type=int, default=0, help="end after this many datagrams")
    ap.add_argument("--idle", type=float, default=0, help="end after this many idle seconds")
    ap.add_argument("--quiet", action="store_true", help="don't echo lines to the terminal")
    a = ap.parse_args()

    os.makedirs(a.out, exist_ok=True)
    start = datetime.datetime.now()
    name = start.strftime("%Y%m%d-%H%M%S") + ".log"
    path = os.path.join(a.out, name)
    link = os.path.join(a.out, "latest.log")
    try:
        os.unlink(link)
    except FileNotFoundError:
        pass
    os.symlink(name, link)

    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
    try:
        s.bind((a.bind, a.port))
    except OSError as e:
        sys.exit(f"netconsole-listen: can't listen on UDP {a.port}: {e}")
    if a.idle:
        s.settimeout(a.idle)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    print(f"netconsole-listen: UDP {a.bind or '*'}:{a.port} -> {path} (Ctrl+C ends)",
          file=sys.stderr, flush=True)

    n, partial = 0, {}
    with open(path, "a", encoding="utf-8") as f:
        f.write(f"# netconsole-listen started {start.isoformat(timespec='seconds')}, UDP {a.port}\n")
        f.flush()
        try:
            while not a.count or n < a.count:
                try:
                    data, (host, _port) = s.recvfrom(65535)
                except socket.timeout:
                    break
                n += 1
                now = datetime.datetime.now().isoformat(timespec="milliseconds")
                # netconsole sends whole lines; a long one may come in pieces: join them
                text = partial.pop(host, "") + data.decode("utf-8", "replace")
                lines = text.split("\n")
                if lines[-1]:
                    partial[host] = lines[-1]
                for line in lines[:-1]:
                    out = f"{now} {host} {line.rstrip(chr(13))}"
                    f.write(out + "\n")
                    if not a.quiet:
                        print(out, flush=True)
                f.flush()
                os.fsync(f.fileno())
        except KeyboardInterrupt:
            pass
        for host, rest in partial.items():
            f.write(f"{datetime.datetime.now().isoformat(timespec='milliseconds')} {host} {rest} [no newline]\n")
    print(f"netconsole-listen: {n} datagrams, {path}", file=sys.stderr)


if __name__ == "__main__":
    main()
