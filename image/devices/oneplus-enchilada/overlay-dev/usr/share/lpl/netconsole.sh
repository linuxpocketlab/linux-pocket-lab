#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# netconsole: the kernel log, line by line, over the USB network to the laptop. Dev
# images only (OnePlus 6 builds without release=yes; never in a release image:
# check-oneplus6 and release.sh fail if it is). For the last kernel lines before a
# CrashDump: the journal and pstore lose them. Off by default. As root:
#   netconsole.sh on [ADDRESS]   on now and at every boot (netconsole= in device.conf)
#   netconsole.sh off            off now and at boot
#   netconsole.sh status
#   netconsole.sh apply          what lpl-netconsole.service runs whenever usb0 appears
# ADDRESS: the laptop's address on the USB link (10.66.0.2-.9, from the phone's DHCP);
# without one the link's broadcast 10.66.0.255, which reaches the laptop whatever address
# it got. Laptop: `make netconsole` (UDP 6666) writes out/netconsole/. Kernel messages
# up to console_loglevel go out (loglevel=7 on the cmdline: all but debug).
# While it is on, usb-gadget.sh stop leaves the USB gadget up at shutdown, so lines up
# to the reboot itself still go out. Runbook: docs/flashing-oneplus6.md, "netconsole".
set -eu

CONF=${LPL_DEVICE_CONF:-/etc/lpl/device.conf}
DEV=${LPL_NETCONSOLE_DEV:-usb0}
CFS=${LPL_NETCONSOLE_CONFIGFS:-/sys/kernel/config/netconsole}
T=$CFS/lpl
LOCAL=10.66.0.1
BROADCAST=10.66.0.255
PORT=6666

die() { echo "netconsole: $*" >&2; exit 1; }

# off | on | an IPv4 address; anything else counts as off (and says so)
setting() {
  v=$(sed -n 's/^netconsole=//p' "$CONF" 2>/dev/null | tail -n1)
  case "$v" in
    ''|off) echo off ;;
    on) echo on ;;
    *) if valid_ip "$v"; then echo "$v"; else echo "netconsole: netconsole=$v in $CONF: not off, on or an address; off" >&2; echo off; fi ;;
  esac
}

valid_ip() {
  echo "$1" | grep -Eqx '([0-9]{1,3}\.){3}[0-9]{1,3}' || return 1
  for o in $(echo "$1" | tr . ' '); do [ "$o" -le 255 ] || return 1; done
}

# write netconsole=VALUE into device.conf, other lines kept (atomic)
save() {
  [ -f "$CONF" ] || die "no $CONF"
  tmp=$(mktemp "$CONF.XXXXXX")
  if grep -q '^netconsole=' "$CONF"; then
    sed "s/^netconsole=.*/netconsole=$1/" "$CONF" > "$tmp"
  else
    cat "$CONF" > "$tmp"; echo "netconsole=$1" >> "$tmp"
  fi
  chmod 0644 "$tmp"; mv "$tmp" "$CONF"
}

stop_target() {
  [ -d "$T" ] || return 0
  [ "$(cat "$T/enabled")" = 0 ] || echo 0 > "$T/enabled"
  rmdir "$T"
}

# start_target REMOTE: (re)configure and enable the target on $DEV
start_target() {
  [ -d "$CFS" ] || modprobe netconsole 2>/dev/null || true
  [ -d "$CFS" ] || die "no $CFS (netconsole module or configfs missing)"
  if [ -d "$T" ]; then
    if [ "$(cat "$T/enabled")" = 1 ]; then
      [ "$(cat "$T/remote_ip")" = "$1" ] && [ "$(cat "$T/dev_name")" = "$DEV" ] && return 0
      echo 0 > "$T/enabled"     # settings change only while off (writing 0 again fails)
    fi
  else
    mkdir "$T"
  fi
  echo "$DEV" > "$T/dev_name"
  echo "$LOCAL" > "$T/local_ip"
  echo "$1" > "$T/remote_ip"
  echo ff:ff:ff:ff:ff:ff > "$T/remote_mac"   # the laptop's MAC isn't known: any host on the link
  echo "$PORT" > "$T/remote_port"
  echo 1 > "$T/enabled" || die "could not enable it on $DEV (kernel log: netpoll)"
  echo "<5>lpl-netconsole: on, $DEV -> $1:$PORT" > /dev/kmsg
}

remote() { [ "$1" = on ] && echo "$BROADCAST" || echo "$1"; }

apply() {
  s=$(setting)
  if [ "$s" = off ]; then stop_target; return 0; fi
  if [ ! -e "/sys/class/net/$DEV" ]; then
    echo "netconsole: $DEV not there yet: on when it appears"; return 0
  fi
  start_target "$(remote "$s")"
  echo "netconsole: on, $DEV -> $(remote "$s"):$PORT"
}

status() {
  echo "setting: $(setting) ($CONF)"
  if [ -d "$T" ]; then
    echo "target: enabled=$(cat "$T/enabled") $(cat "$T/dev_name") $(cat "$T/local_ip") -> $(cat "$T/remote_ip"):$(cat "$T/remote_port")"
  else
    echo "target: none"
  fi
}

[ "$(id -u)" = 0 ] || die "run it as root"
case "${1:-}" in
  on)
    if [ -n "${2:-}" ]; then valid_ip "$2" || die "not an IPv4 address: $2"; fi
    save "${2:-on}"; apply ;;
  off) save off; stop_target; echo "netconsole: off" ;;
  apply) apply ;;
  status) status ;;
  *) echo "usage: $0 on [ADDRESS] | off | status | apply" >&2; exit 2 ;;
esac
