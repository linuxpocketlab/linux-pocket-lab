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
           refused command while state/sudo-fail exists. With state/suspend ("fail" or
           "ok") `systemctl suspend` acts as an attempt: the made-up suspend_stats count
           it, then what sleep-hook.sh post does ($LPL_RESUMED, `phonectl power resumed`)

The volume needs no stand-in: the VM has a sound card and PipeWire (run-vm.sh, ADR 0026).
"""
import json
import os
import subprocess
import sys
import time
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
    if args[-1] == "suspend" and (STATE / "suspend").exists():
        suspend_attempt((STATE / "suspend").read_text().strip() == "ok")
    return 0


def suspend_attempt(ok):
    """Count it as the kernel does (the OnePlus 6's stuck USB controller when not ok)."""
    stats = Path(os.environ["LPL_SUSPEND_STATS"])
    for name in ("success",) if ok else ("fail", "failed_suspend"):
        (stats / name).write_text(f"{int((stats / name).read_text()) + 1}\n")
    if not ok:
        for name, value in (("dev", "a600000.usb"), ("step", "suspend"), ("errno", "-11")):
            (stats / f"last_failed_{name}").write_text(value + "\n")
    Path(os.environ["LPL_RESUMED"]).write_text(f"{time.monotonic()}\n")
    subprocess.run(["phonectl", "power", "resumed"], check=True)


if __name__ == "__main__":
    sys.exit({"busctl": busctl, "sudo": sudo}[TOOL](sys.argv[1:]))
