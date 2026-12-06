#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# VM-only workaround for QEMU 6.2 (headless virtio-gpu never connects output 2); not shipped in the image.
"""Simulate plugging / unplugging the dev VM's 2nd virtio-gpu output (dock-mode tests).

Runs inside the VM as root, fed from the host:
    ssh -p 2222 root@127.0.0.1 'python3 - on|off [CONNECTOR]' < tests/vm-hotplug.py

Why: QEMU's virtio-gpu (max_outputs=2) only reports output 2 as connected when a QEMU UI
shows it; with -display none it never is. Forcing the DRM connector through sysfs makes
it "connected", but virtio-gpu sends no hotplug uevent for that, so sway (wlroots) does
not notice. Switching to another VT and back makes wlroots rescan the connectors.
`off` returns the connector to auto-detect (= disconnected without a UI).
"""
import fcntl
import glob
import os
import sys
import time

VT_ACTIVATE, VT_WAITACTIVE = 0x5606, 0x5607
SPARE_VT = 12   # no getty there (logind spawns autovt only on tty1-6)

state = sys.argv[1] if len(sys.argv) > 1 else ""
connector = sys.argv[2] if len(sys.argv) > 2 else "Virtual-2"
if state not in ("on", "off"):
    sys.exit("usage: vm-hotplug.py on|off [CONNECTOR]")

paths = glob.glob(f"/sys/class/drm/card*-{connector}/status")
if not paths:
    sys.exit(f"vm-hotplug: no DRM connector {connector}")
with open(paths[0], "w") as f:
    f.write("on" if state == "on" else "detect")

with open("/sys/class/tty/tty0/active") as f:
    current = int(f.read().strip().removeprefix("tty"))
fd = os.open("/dev/tty0", os.O_RDWR)
for vt in (SPARE_VT, current):
    fcntl.ioctl(fd, VT_ACTIVATE, vt)
    fcntl.ioctl(fd, VT_WAITACTIVE, vt)
    time.sleep(0.3)
