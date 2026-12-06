#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Wi-Fi check, run INSIDE the VM as root (smoke.sh copies it in): wifi-hwsim.sh
# Two mac80211_hwsim radios: iwd runs an access point on the second, phonectl wifi (as
# phone, no root: it hands the passphrase to iwd as an agent, ADR 0022) scans and
# connects the first and gets a DHCP lease from iwd's AP; iwd saves the network itself
# (/var/lib/iwd/<name>.psk). Prints PASS/FAIL lines; exit 1 if any check failed. Cleans up.
asphone() { runuser -u phone -- env HOME=/home/phone "$@"; }
phonectl() { asphone /usr/local/bin/phonectl "$@"; }
typing() { asphone python3 /tmp/pty-answers.py "$@" >/tmp/lpl-wifi.log 2>&1; }
SSID='lpl-test (ü)'    # not only [A-Za-z0-9 _-]: iwd names the file "=<hex>.psk"
PASSPHRASE=' sp\ce pass'  # leading blank + backslash: must reach iwd unchanged
FILE=/var/lib/iwd/=$(printf '%s' "$SSID" | od -An -tx1 | tr -d ' \n').psk
FAILED=0
pass() { echo "PASS  wifi: $1"; }
fail() { echo "FAIL  wifi: $1"; FAILED=1; }
json() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not ($1))"; }
cleanup() {
  phonectl wifi on >/dev/null 2>&1     # the off state would be kept across reboots
  iwctl known-networks "$SSID" forget >/dev/null 2>&1
  [ -n "$AP" ] && iwctl ap "$AP" stop >/dev/null 2>&1
  modprobe -r mac80211_hwsim 2>/dev/null
  sync    # the VM may be powered off right after: keep the removal
}
trap cleanup EXIT
# A run cut off by a power-off leaves the file (even empty) on the VM's disk: iwd then
# knows the network and the passphrase below would never be used.
rm -f "$FILE"

# Names: wlan0/wlan1 on a fresh boot, higher after a module reload. Station = first.
# Both radios must be known to iwd: on the first load after boot it sometimes fails to
# set one up ("NEW_INTERFACE failed: Too many open files in system", 2026-11-28), and it
# stays missing until the module is reloaded.
radios_ready() {
  local list
  for _ in $(seq 20); do
    W=($(ls /sys/class/net | grep '^wlan' | sort -V))
    [ ${#W[@]} -eq 2 ] && list=$(iwctl device list 2>/dev/null) \
      && grep -qw "${W[0]}" <<<"$list" && grep -qw "${W[1]}" <<<"$list" && return 0
    sleep 0.25
  done
  return 1
}
for try in 1 2 3; do
  modprobe mac80211_hwsim radios=2 || { fail "modprobe mac80211_hwsim"; exit 1; }
  sleep 1   # iwd replaces the kernel's interfaces with its own
  radios_ready && break
  [ "$try" = 3 ] && { fail "iwd set up both hwsim radios (3 tries)"; exit 1; }
  echo "wifi: iwd is missing a radio, reloading mac80211_hwsim (try $try)"
  modprobe -r mac80211_hwsim
done
STA=${W[0]} AP=${W[1]}
iwctl device "$AP" set-property Mode ap && iwctl ap "$AP" start "$SSID" "$PASSPHRASE" \
  && pass "iwd access point on $AP (hwsim)" || { fail "iwd access point on ${AP:-wlan?}"; exit 1; }

# phonectl may see the station a moment later than iwctl: wait for it, up to 10 s.
for _ in $(seq 40); do
  phonectl wifi status --json 2>/dev/null | json "d['available'] and d['device'] == '$STA'" && break
  sleep 0.25
done
phonectl wifi status --json | json "d['available'] and d['device'] == '$STA'" \
  && pass "status: $STA available" || fail "status: $STA available"
phonectl wifi list --scan --json | json "any(n['ssid'] == '$SSID' and n['security'] == 'psk' for n in d)" \
  && pass "list --scan finds the AP" || fail "list --scan finds the AP"

# a wrong passphrase, typed on a terminal: refused, iwd keeps nothing
typing 'Passphrase for' wrong-passphrase -- phonectl wifi connect "$SSID"
[ $? = 1 ] && [ ! -e "$FILE" ] && pass "wrong passphrase: refused, nothing saved" \
  || { fail "wrong passphrase"; cat /tmp/lpl-wifi.log; }

START=$SECONDS      # passphrase on stdin, no terminal: sudo couldn't ask, so none is used
printf '%s\n' "$PASSPHRASE" | asphone setsid -w phonectl wifi connect "$SSID" >/tmp/lpl-wifi.log 2>&1 \
  && pass "connect as phone without root (passphrase via stdin, iwd agent) in $((SECONDS - START)) s" \
  || { fail "connect"; cat /tmp/lpl-wifi.log; }
phonectl wifi status --json \
  | json "d['state'] == 'connected' and d['ssid'] == '$SSID' and any('.' in a for a in d['addresses'])" \
  && pass "connected with an IPv4 address from iwd's DHCP" || fail "connected with an IPv4 address"
[ "$(stat -c '%a %U' "$FILE" 2>/dev/null)" = "600 root" ] && phonectl wifi list --json | json "any(n['ssid'] == '$SSID' and n['known'] for n in d)" \
  && pass "iwd saved the network itself: $FILE (0600 root), known" || fail "saved network $FILE (0600 root)"

# off and on again (rfkill, written as phone); off also takes the AP's radio down
phonectl wifi off >/dev/null && phonectl wifi status --json \
  | json "d['available'] and d['powered'] is False and d['state'] == 'off' and d['ssid'] is None" \
  && grep -qx 1 /sys/class/rfkill/*/soft && ! phonectl wifi list 2>/tmp/lpl-wifi.log \
  && grep -q 'phonectl wifi on' /tmp/lpl-wifi.log \
  && pass "off: radio blocked, status off (still available), list says how to switch on" \
  || { fail "wifi off"; cat /tmp/lpl-wifi.log; phonectl wifi status; }
phonectl wifi on >/dev/null && phonectl wifi status --json | json "d['powered'] is True and d['device'] == '$STA'" \
  && ! grep -qx 1 /sys/class/rfkill/*/soft && pass "on: station back" || { fail "wifi on"; phonectl wifi status; }
iwctl device "$STA" set-property Powered off && phonectl wifi status --json | json "d['state'] == 'off'" \
  && phonectl wifi on >/dev/null && phonectl wifi status --json | json "d['powered'] is True" \
  && pass "on also powers up a device switched off in iwd" || { fail "wifi on after iwctl power off"; phonectl wifi status; }
sleep 7     # systemd-rfkill saves the (unblocked) state a few seconds after a change

exit $FAILED
