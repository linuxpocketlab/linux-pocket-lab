#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Type keys into a VNC server like a remote viewer would (stdlib RFB 3.8 client).

Run where the server listens (smoke.sh copies it into the VM):
  python3 vnc-type.py TEXT...      each argument typed in order; specials as words:
                                   {Enter} {Escape} {Ctrl-c}
Connects to 127.0.0.1:5900 with security type None (wayvnc without auth, ADR 0015).
"""
import socket
import struct
import sys
import time

SPECIAL = {"{Enter}": [0xFF0D], "{Escape}": [0xFF1B], "{Ctrl-c}": [0xFFE3, ord("c")]}


def connect(host="127.0.0.1", port=5900):
    s = socket.create_connection((host, port), timeout=5)
    if not s.recv(12).startswith(b"RFB "):
        sys.exit("vnc-type: not an RFB server")
    s.sendall(b"RFB 003.008\n")
    n = s.recv(1)[0]
    if 1 not in s.recv(n):
        sys.exit("vnc-type: server wants authentication")
    s.sendall(b"\x01")
    if s.recv(4) != b"\0\0\0\0":
        sys.exit("vnc-type: security handshake failed")
    s.sendall(b"\x01")                                  # ClientInit: shared
    hdr = s.recv(24)
    s.recv(struct.unpack(">I", hdr[20:24])[0])           # server name
    return s


def key(s, keysym, down):
    s.sendall(struct.pack(">BBxxI", 4, 1 if down else 0, keysym))   # KeyEvent


def chord(s, keysyms):
    for k in keysyms:
        key(s, k, True)
    for k in reversed(keysyms):
        key(s, k, False)
    time.sleep(0.03)


def main(args):
    s = connect()
    for arg in args:
        if arg in SPECIAL:
            chord(s, SPECIAL[arg])
        else:
            for c in arg:
                chord(s, [ord(c)])                       # Latin-1 keysym = code point
    time.sleep(0.3)
    s.close()


if __name__ == "__main__":
    main(sys.argv[1:])
