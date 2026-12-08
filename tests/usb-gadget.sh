#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# USB gadget check, run INSIDE the VM as root (smoke.sh copies it and the OnePlus 6
# script in).
# dummy_hcd is a fake USB controller with the host side in the same machine; g_ether is
# loaded first, as it is built into the OnePlus 6 kernel, so usb-gadget.sh has to release
# it. Prints PASS/FAIL lines; exit 1 if any check failed. Cleans up.
# dummy_hcd (the fake controller) is loaded once and never unloaded during a run: after
# the ECM gadget's usb0 goes, the kernel keeps its empty "net" class directory under
# gadget.0 (6.12, seen in the VM: also without g_ether). Reloaded, dummy_hcd's new
# gadget.0 can get the old one's address, the kernel finds that stale directory, and
# gadget starts fail ("kobject_add_internal failed for usb0 (error: -2 parent: net)"),
# mostly for the rest of the boot. A phone never unloads its controller.
S=/tmp/usb-gadget-under-test.sh
G=/sys/kernel/config/usb_gadget/lpl
UDC=/sys/class/udc/dummy_udc.0
FAILED=0
pass() { echo "PASS  usb: $1"; }
fail() { echo "FAIL  usb: $1"; FAILED=1; }
cleanup() {
  sh "$S" stop >/dev/null 2>&1
  modprobe -r g_ether 2>/dev/null       # not dummy_hcd (above)
}
trap cleanup EXIT

modprobe dummy_hcd && modprobe g_ether && [ "$(cat $UDC/function)" = g_ether ] \
  && pass "g_ether holds the fake controller" || { fail "set up dummy_hcd + g_ether"; exit 1; }
sh "$S" start && [ "$(cat $UDC/function)" = lpl ] \
  && pass "start releases g_ether and binds our gadget" || fail "start releases g_ether and binds our gadget"
for _ in $(seq 20); do lsusb_ok=; grep -qx "Linux Pocket Lab" /sys/bus/usb/devices/*/manufacturer 2>/dev/null && { lsusb_ok=1; break; }; sleep 0.25; done
[ -n "$lsusb_ok" ] && pass "the host side enumerates it" || fail "the host side enumerates it"
sh "$S" start && [ "$(cat $UDC/function)" = lpl ] \
  && pass "start again: no change" || fail "start again"
# a failed start leaves the configfs tree without a controller: the next start recovers
echo "" > $G/UDC
sh "$S" start && [ "$(cat $UDC/function)" = lpl ] \
  && pass "start after a failed start" || fail "start after a failed start"
sh "$S" stop && [ ! -e $G ] && pass "stop removes it" || fail "stop removes it"
exit $FAILED
