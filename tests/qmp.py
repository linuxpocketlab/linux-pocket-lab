#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Type into the dev VM's (virtual) hardware keyboard through QEMU's QMP socket.

    python3 tests/qmp.py type TEXT [SOCKET]     (default socket: out/qmp.sock, see run-vm.sh)
    python3 tests/qmp.py tap X Y [SOCKET]       a click with the VM's tablet; X and Y are
                                                fractions (0..1) of the screen
    python3 tests/qmp.py drag X Y X2 Y2 [SOCKET]   press at X Y, move to X2 Y2, release
    python3 tests/qmp.py move X Y [SOCKET]      move the pointer only. A surface that opens
                                                under a resting pointer gets no input
                                                until the pointer moves
    python3 tests/qmp.py key QCODE [SOCKET]     one key, e.g. "power" (the power button)
    python3 tests/qmp.py wake [SOCKET]          wake the suspended VM
    python3 tests/qmp.py screendump FILE [SOCKET]   the screen as a PPM file (QEMU writes
                                                it; FILE is made absolute). Works without
                                                SSH: the release VM (tests/release-vm.sh)

TEXT: digits, letters, space, "/", "-", "_"; "\\n" (a real newline) = Enter.
Used by tests/smoke.sh to enter the lock screen PIN through the real input + PAM path,
and to tap the nav bar.
"""
import json
import socket
import sys
import time

QCODE = {"\n": "ret", " ": "spc", "/": "slash", "-": "minus"}
SHIFTED = {"_": "minus"}              # with shift; and capitals


def main():
    verb = sys.argv[1] if len(sys.argv) > 1 else ""
    tap = len(sys.argv) >= 4 and verb in ("tap", "move")
    drag = len(sys.argv) >= 6 and verb == "drag"
    if not (tap or drag or (verb in ("type", "key", "screendump") and len(sys.argv) >= 3)
            or verb == "wake"):
        sys.exit(__doc__)
    sock_arg = 6 if drag else 4 if tap else 2 if verb == "wake" else 3
    path = sys.argv[sock_arg] if len(sys.argv) > sock_arg else "out/qmp.sock"
    s = socket.socket(socket.AF_UNIX)
    s.connect(path)
    f = s.makefile("rw")
    f.readline()                                   # QMP greeting

    def cmd(c):
        f.write(json.dumps(c) + "\n")
        f.flush()
        while True:                                # skip async events
            r = json.loads(f.readline())
            if "return" in r or "error" in r:
                return r

    cmd({"execute": "qmp_capabilities"})
    if verb == "screendump":
        import os
        r = cmd({"execute": "screendump",
                 "arguments": {"filename": os.path.abspath(sys.argv[2])}})
        if "error" in r:
            sys.exit(f"qmp.py: {r['error']}")
        return
    if verb in ("key", "wake"):
        r = cmd({"execute": "system_wakeup"} if verb == "wake" else
                {"execute": "send-key",
                 "arguments": {"keys": [{"type": "qcode", "data": sys.argv[2]}]}})
        if "error" in r:
            sys.exit(f"qmp.py: {r['error']}")
        return
    if tap or drag:
        def move(x, y):
            return [{"type": "abs", "data": {"axis": axis, "value": int(v * 0x7fff)}}
                    for axis, v in (("x", x), ("y", y))]

        def button(down):
            return [{"type": "btn", "data": {"button": "left", "down": down}}]

        x, y, *end = (float(v) for v in sys.argv[2:6 if drag else 4])
        path = [move(x + (end[0] - x) * i / 8, y + (end[1] - y) * i / 8)
                for i in range(1, 9)] if drag else []
        for events in (move(x, y), *([] if verb == "move" else
                                     [button(True), *path, button(False)])):
            r = cmd({"execute": "input-send-event", "arguments": {"events": events}})
            if "error" in r:
                sys.exit(f"qmp.py: {r['error']}")
            time.sleep(0.15)
        return
    for ch in sys.argv[2]:
        shift = ch in SHIFTED or "A" <= ch <= "Z"
        code = SHIFTED.get(ch) or QCODE.get(ch) or ch.lower()
        if not (code in QCODE.values() or code in SHIFTED.values() or code.isdigit() or "a" <= code <= "z"):
            sys.exit(f"qmp.py: can't type {ch!r}")
        keys = [{"type": "qcode", "data": c} for c in (["shift"] if shift else []) + [code]]
        r = cmd({"execute": "send-key", "arguments": {"keys": keys}})
        if "error" in r:
            sys.exit(f"qmp.py: {r['error']}")
        time.sleep(0.1)


if __name__ == "__main__":
    main()
