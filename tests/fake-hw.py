#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Stand-ins for hardware the dev VM doesn't have, for tests/smoke.sh. Installed in the
VM as DIR/fake-hw.py with a symlink DIR/bin/TOOL (put on PATH) per tool it replaces;
its state is in DIR/state:

  busctl   logind's SetBrightness writes state/backlight/NAME/brightness; every other
           call goes to the real busctl. Use with LPL_SYS_BACKLIGHT=DIR/state/backlight
           BlueZ (org.bluez): one adapter, powered unless the last event written to
           state/rfkill-dev (LPL_RFKILL_DEV) blocks it
  sudo     appends its arguments to state/sudo.log and runs nothing; fails like a
           refused command while state/sudo-fail exists

The volume needs no stand-in: the VM has a sound card and PipeWire (run-vm.sh, ADR 0026).
"""
import json
import os
import sys
from pathlib import Path

TOOL = os.path.basename(sys.argv[0])
STATE = Path(sys.argv[0]).absolute().parent.parent / "state"


def bluez(args):
    dev = STATE / "rfkill-dev"
    data = dev.read_bytes() if dev.exists() else b""
    powered = not (data and data[-2])          # struct rfkill_event: ..., soft, hard
    prop = lambda v: {"type": "", "data": v}
    objects = {"/org/bluez/hci0": {"org.bluez.Adapter1": {"Powered": prop(powered)}},
               "/org/bluez/hci0/dev_1": {"org.bluez.Device1": {
                   "Alias": prop("Test headset"), "Connected": prop(powered)}}}
    if "GetManagedObjects" in args:
        print(json.dumps({"type": "a{oa{sa{sv}}}", "data": [objects]}))
    return 0


def busctl(args):
    if "org.bluez" in args:
        return bluez(args)
    if "SetBrightness" in args:
        name, value = args[-2:]
        (STATE / "backlight" / name / "brightness").write_text(value + "\n")
        return 0
    os.execv("/usr/bin/busctl", ["busctl", *args])


def sudo(args):
    with open(STATE / "sudo.log", "a") as log:
        log.write(" ".join(args) + "\n")
    if (STATE / "sudo-fail").exists():
        print("sudo: a password is required", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit({"busctl": busctl, "sudo": sudo}[TOOL](sys.argv[1:]))
