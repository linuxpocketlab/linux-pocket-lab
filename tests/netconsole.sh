#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# netconsole check (OnePlus 6 dev images), run INSIDE the VM as root (smoke.sh copies
# it in with the phone's usb-gadget.sh, netconsole.sh and the laptop's listener).
# dummy_hcd is a fake USB controller with the host side in the same machine: our gadget
# makes usb0 (the phone's side), its host side goes into a network namespace with the
# laptop's address and runs scripts/netconsole-listen.py. Kernel lines must arrive there,
# by broadcast and to the laptop's address, also after the gadget's stop (shutdown).
# Prints PASS/FAIL lines; exit 1 if any check failed. Cleans up.
G=/tmp/usb-gadget-under-test.sh
N=/tmp/netconsole-under-test.sh
L=/tmp/netconsole-listen.py
NS=lplnc
CONF=/tmp/nc-device.conf
OUT=/tmp/nc-out
SETUP=/tmp/nc-setup.log   # what the setup printed, shown if it fails
export LPL_DEVICE_CONF=$CONF
FAILED=0
pass() { echo "PASS  netconsole: $1"; }
fail() { echo "FAIL  netconsole: $1"; FAILED=1; }
LPID=
cleanup() {
  [ -n "$LPID" ] && kill "$LPID" 2>/dev/null
  sh "$N" off >/dev/null 2>&1
  sh "$G" stop >/dev/null 2>&1
  ip netns del $NS 2>/dev/null
  modprobe -r netconsole g_ether dummy_hcd 2>/dev/null
  rm -rf "$OUT" "$CONF" "$SETUP"
}
trap cleanup EXIT

# arrived TEXT: the listener wrote a line with TEXT within 5 s
arrived() {
  for _ in $(seq 25); do grep -qF "$1" "$OUT"/latest.log 2>/dev/null && return 0; sleep 0.2; done
  return 1
}

printf 'internal_output=Virtual-1\nnetconsole=off\n' > $CONF
# g_ether first, as on the phone (built in there) and in tests/usb-gadget.sh. Making the
# gadget again after dummy_hcd was reloaded (tests/usb-gadget.sh ran before) fails now
# and then in the VM ("kobject_add_internal failed for usb0 ... parent: net"; seen in
# plain start / stop cycles too, without netconsole or a namespace): then once more.
setup_output() { echo "--- setup"; cat $SETUP; echo "--- dmesg"; dmesg | tail -n 40; }
up=
: > $SETUP
for try in 1 2 3; do
  echo "try $try" >> $SETUP
  { modprobe dummy_hcd && modprobe g_ether && sh "$G" start; } >> $SETUP 2>&1 && { up=1; break; }
  { sh "$G" stop; modprobe -r g_ether dummy_hcd; } >> $SETUP 2>&1; sleep 0.5
done
[ -n "$up" ] || { fail "set up dummy_hcd + gadget"; setup_output; exit 1; }
for _ in $(seq 25); do [ -e /sys/class/net/usb0 ] && break; sleep 0.2; done
host=$(tr -d '\0' < /sys/kernel/config/usb_gadget/lpl/functions/ecm.usb0/host_addr)
HIF=
for _ in $(seq 25); do
  for i in /sys/class/net/*; do [ "$(cat "$i/address")" = "$host" ] && HIF=${i##*/}; done
  [ -n "$HIF" ] && break; sleep 0.2
done
[ -e /sys/class/net/usb0 ] && [ -n "$HIF" ] || { fail "usb0 and its host side ($host)"; setup_output; exit 1; }
ip link set usb0 up && ip addr add 10.66.0.1/24 dev usb0
ip netns add $NS && ip link set "$HIF" netns $NS \
  && ip -n $NS addr add 10.66.0.9/24 dev "$HIF" && ip -n $NS link set "$HIF" up \
  || { fail "laptop side in a network namespace"; exit 1; }
ip netns exec $NS python3 -I "$L" --out "$OUT" --quiet 2>/tmp/nc-listen.err &
LPID=$!
for _ in $(seq 25); do [ -e "$OUT"/latest.log ] && break; sleep 0.2; done

sh "$N" apply >/dev/null && [ ! -d /sys/kernel/config/netconsole/lpl ] \
  && pass "off by default: no target" || fail "off by default: no target"
echo "<4>lpl-nc-test off" > /dev/kmsg
sleep 1
! grep -qF "lpl-nc-test off" "$OUT"/latest.log && pass "off: nothing sent" || fail "off: nothing sent"

sh "$N" on >/dev/null && grep -qx 'netconsole=on' $CONF \
  && [ "$(cat /sys/kernel/config/netconsole/lpl/enabled)" = 1 ] \
  && pass "on: device.conf netconsole=on, target enabled" || fail "on: device.conf netconsole=on, target enabled"
echo "<4>lpl-nc-test broadcast" > /dev/kmsg
arrived "lpl-nc-test broadcast" && arrived "lpl-netconsole: on, usb0 -> 10.66.0.255:6666" \
  && pass "on: kernel lines reach the laptop (link broadcast)" || fail "on: kernel lines reach the laptop (link broadcast)"

sh "$N" on 10.66.0.9 >/dev/null && grep -qx 'netconsole=10.66.0.9' $CONF \
  && grep -qx 'internal_output=Virtual-1' $CONF && echo "<4>lpl-nc-test unicast" > /dev/kmsg \
  && arrived "lpl-nc-test unicast" \
  && pass "on ADDRESS: to the laptop's address, other device.conf lines kept" \
  || fail "on ADDRESS: to the laptop's address, other device.conf lines kept"
sh "$N" on 10.66.0.300 >/dev/null 2>&1 && fail "on: a bad address is refused" \
  || { grep -qx 'netconsole=10.66.0.9' $CONF && pass "on: a bad address is refused"; } || fail "on: a bad address is refused"

# shutdown: lpl-usb-gadget's stop must leave usb0 up while netconsole is on
sh "$G" stop | grep -q "netconsole on: gadget left up" && [ -e /sys/class/net/usb0 ] \
  && echo "<4>lpl-nc-test after stop" > /dev/kmsg && arrived "lpl-nc-test after stop" \
  && pass "gadget stop (shutdown) keeps usb0 while on, lines still arrive" \
  || fail "gadget stop (shutdown) keeps usb0 while on, lines still arrive"

# usb0 made again (as by udev + lpl-netconsole.service): apply enables it again
echo 0 > /sys/kernel/config/netconsole/lpl/enabled
sh "$N" apply >/dev/null && echo "<4>lpl-nc-test reapplied" > /dev/kmsg && arrived "lpl-nc-test reapplied" \
  && pass "apply (usb0 appeared) switches it on again" || fail "apply (usb0 appeared) switches it on again"

sh "$N" off >/dev/null && grep -qx 'netconsole=off' $CONF && [ ! -d /sys/kernel/config/netconsole/lpl ] \
  && echo "<4>lpl-nc-test after off" > /dev/kmsg && sleep 1 && ! grep -qF "lpl-nc-test after off" "$OUT"/latest.log \
  && pass "off: target gone, nothing sent" || fail "off: target gone, nothing sent"
sh "$G" stop >/dev/null && [ ! -e /sys/kernel/config/usb_gadget/lpl ] \
  && pass "off: gadget stop removes it again" || fail "off: gadget stop removes it again"
[ $FAILED = 1 ] && { echo "--- listener"; cat /tmp/nc-listen.err "$OUT"/latest.log; dmesg | grep -iE 'netconsole|netpoll' | tail; }
exit $FAILED
