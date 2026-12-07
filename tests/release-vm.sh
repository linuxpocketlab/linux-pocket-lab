#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# make test-release: the release image's first start (ADR 0022), in a VM, with no SSH
# (the release image has no key). Boots a copy of out/release/ (make image-release),
# looks at the screen (QMP screendump, tests/ppm.py), types through the VM's keyboard
# (tests/qmp.py) and reads the disk with debugfs before and after.
#   1. the image as built: no key, no password, first-start marker, empty machine-id...
#   2. first boot: the PIN pad asks for a new PIN; a short one and two different ones are
#      refused; the same PIN twice sets it and unlocks; then the terminal asks for the
#      admin password (phonectl setup): the PIN is refused, a new one is set
#   3. on the disk: phone's password is that PIN, root's the admin password, markers gone,
#      machine-id made, host keys made, no unit enabled by the first boot, journal lines
#   4. second boot: the normal PIN pad; a wrong PIN stays locked, the new PIN unlocks
# Screenshots: out/screenshots/release-*.png. Not part of make test (own image).
set -uo pipefail
cd "$(dirname "$0")/.."

SRC=out/release DIR=out/release/test PIN=25802580 ADMIN=adminpass1
IMG="$DIR/lpl-amd64.img?offset=1048576"         # partition 1 starts at 1 MiB (amd64-vm.yaml)
QMP="$DIR/qmp.sock"
DEBUGFS=$(command -v debugfs || echo /sbin/debugfs)
FAILED=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }
dfs() { "$DEBUGFS" -R "$1" "$IMG" 2>>"$DIR/debugfs.err"; }   # errors: DIR/debugfs.err
has() { dfs "stat $1" | grep -q '^Inode:'; }

for f in vmlinuz initrd.img lpl-amd64.img; do
  [ -s "$SRC/$f" ] || { echo "missing $SRC/$f — run: make image-release" >&2; exit 2; }
done
if (exec 3<>/dev/tcp/127.0.0.1/2222) 2>/dev/null; then
  echo "Port 2222 is in use (a VM running?) — stop it first." >&2; exit 2
fi
rm -rf "$DIR"; mkdir -p "$DIR" out/screenshots
cp --sparse=always "$SRC/lpl-amd64.img" "$SRC/vmlinuz" "$SRC/initrd.img" "$DIR/"

# ---- 1. the image as built ----
SHADOW=$(dfs "cat /etc/shadow")
echo "$SHADOW" | grep -q '^phone:!' && echo "$SHADOW" | grep -qE '^root:[*!]' \
  && pass "image: no password for phone or root" || fail "image: passwords (release.sh)"
! has /root/.ssh/authorized_keys && ! has /home/phone/.ssh/authorized_keys \
  && pass "image: no SSH key (phone, root)" || fail "image: an SSH key is in the release image"
has /var/lib/lpl/first-start && has /var/lib/lpl/first-start-admin \
  && pass "image: first-start markers (PIN, admin password)" || fail "image: no first-start markers"
dfs "cat /etc/ssh/sshd_config.d/00-lpl-release.conf" | grep -qx 'AuthorizedKeysFile /etc/ssh/authorized_keys/%u' \
  && pass "image: SSH keys only from root's /etc/ssh/authorized_keys/" || fail "image: sshd AuthorizedKeysFile"
[ "$(dfs "stat /etc/machine-id" | grep -o 'Size: [0-9]*' | head -1)" = "Size: 0" ] && ! has /var/lib/dbus/machine-id \
  && pass "image: machine-id empty (made on the first boot)" || fail "image: machine-id set at build"
dfs "cat /etc/lpl/device.conf" | grep -qx 'lock_on_start=yes' \
  && pass "image: lock_on_start=yes" || fail "image: lock_on_start"
dfs "stat /etc/systemd/system/systemd-firstboot.service" | grep -q 'Fast link dest: "/dev/null"' \
  && pass "image: systemd-firstboot masked" || fail "image: systemd-firstboot not masked"
IMAGE=$(dfs "cat /usr/lib/os-release" | sed -nE 's/^(IMAGE_ID|IMAGE_VERSION|BUILD_ID)=//p' | tr '\n' ' ')
[[ $IMAGE =~ ^lpl-amd64-release\ ([0-9a-f]{40}(-dirty)?|unknown)\ ([0-9]+|local)\ $ ]] \
  && pass "image: identity in os-release (${IMAGE% })" || fail "image: IMAGE_ID / IMAGE_VERSION / BUILD_ID: '$IMAGE'"
! has /usr/bin/wayvnc && pass "image: no wayvnc" || fail "image: wayvnc installed"
has /etc/systemd/system/sysinit.target.wants/nftables.service \
  && dfs "cat /etc/nftables.conf" | cmp -s - image/overlay/etc/nftables.conf \
  && pass "image: firewall on at boot (ADR 0024)" || fail "image: firewall (nftables.service, /etc/nftables.conf)"
dfs "cat /etc/sysctl.d/90-lpl-hardening.conf" | cmp -s - image/overlay/etc/sysctl.d/90-lpl-hardening.conf \
  && pass "image: hardening sysctls (TIOCSTI, ptrace_scope 1)" || fail "image: /etc/sysctl.d/90-lpl-hardening.conf"
dfs "stat /etc/localtime" | grep -q 'zoneinfo/Etc/UTC' \
  && pass "image: time zone Etc/UTC (not the build machine's)" || fail "image: time zone"
# enabled units, to compare after the first boot (presets must not add any)
units() { python3 - "$DEBUGFS" "$IMG" <<'EOF'
import subprocess, sys
def ls(d):
    out = subprocess.run([sys.argv[1], "-R", f"ls -p {d}", sys.argv[2]], capture_output=True, text=True).stdout
    # /INODE/MODE/UID/GID/NAME/SIZE/
    return [l.split("/")[5] for l in out.splitlines() if l.startswith("/")]
for d in ls("/etc/systemd/system"):
    if d.endswith((".wants", ".requires")):
        for u in ls(f"/etc/systemd/system/{d}"):
            if u not in (".", ".."):
                print(f"{d}/{u}")
EOF
}
UNITS_BEFORE=$(units)

VM=
boot() {   # boot [--no-clock]
  bash scripts/run-vm.sh --headless --dir="$DIR" "$@" > "$DIR/qemu.log" 2>&1 &
  VM=$!
  for _ in $(seq 1 50); do [ -S "$QMP" ] && break; sleep 0.2; done
}
halt() {   # after the VM's own sync: QEMU is ended, nothing is left unwritten that matters
  python3 tests/qmp.py screendump "$DIR/last.ppm" "$QMP" >/dev/null 2>&1
  kill "$(cat "$DIR/qemu.pid" 2>/dev/null)" 2>/dev/null; wait "$VM" 2>/dev/null; VM=
  rm -f "$QMP"
}
trap '[ -n "$VM" ] && halt' EXIT
# shot NAME: screendump -> out/screenshots/release-NAME.png; exit 0 if the PIN pad shows
shot() {
  python3 tests/qmp.py screendump "$DIR/$1.ppm" "$QMP" && sleep 0.5 \
    && python3 tests/ppm.py keypad "$DIR/$1.ppm" "out/screenshots/release-$1.png" >/dev/null
}
# keypad SECONDS: wait until the PIN pad shows; nokeypad SECONDS: until it is gone
keypad() { for _ in $(seq 1 "$1"); do shot "$2" && return 0; sleep 1; done; return 1; }
nokeypad() { for _ in $(seq 1 "$1"); do shot "$2" || return 0; sleep 1; done; return 1; }
type_() { python3 tests/qmp.py type "$1" "$QMP"; }

# ---- 2. first boot ----
# like a phone: RTC at 2020, no internet (no time sync); only the clock floor sets the time
echo "Booting the release VM (first boot, no clock)..."
boot --no-clock
keypad 120 first && pass "first boot: PIN pad (choose a PIN) before anything else" \
  || { fail "first boot: no PIN pad (see $DIR/serial.log)"; exit 1; }
type_ $'1234\n'; sleep 2
type_ $'111111\n'; sleep 1; type_ $'222222\n'; sleep 3
keypad 1 refused && pass "first start: a 4-digit PIN and two different PINs are refused" \
  || fail "first start: refused PINs unlocked the session"
type_ "$PIN"$'\n'; sleep 1; shot again >/dev/null
type_ "$PIN"$'\n'
nokeypad 20 unlocked && pass "first start: the same PIN twice sets it and unlocks" \
  || fail "first start: still at the PIN pad after the new PIN"
sleep 6; shot setup >/dev/null      # the terminal: phonectl setup, keyboard shown
type_ "$PIN"$'\n'; sleep 1; type_ "$PIN"$'\n'; sleep 3     # the PIN: refused
type_ "$ADMIN"$'\n'; sleep 1; type_ "$ADMIN"$'\n'; sleep 3
shot timezone >/dev/null            # "Time zone [UTC]:"
type_ $'Nowhere/Atlantis\n'; sleep 1       # not a zone: asked again
type_ $'America/New_York\n'; sleep 4
shot session >/dev/null
halt

# ---- 3. on the disk ----
HASH=$(dfs "cat /etc/shadow" | sed -n 's/^phone:\([^:]*\):.*/\1/p')
python3 -W ignore -c 'import crypt, sys; sys.exit(crypt.crypt(sys.argv[1], sys.argv[2]) != sys.argv[2])' "$PIN" "$HASH" 2>/dev/null \
  && pass "phone's password is the new PIN" || fail "phone's password is not the new PIN ($HASH)"
RHASH=$(dfs "cat /etc/shadow" | sed -n 's/^root:\([^:]*\):.*/\1/p')
python3 -W ignore -c 'import crypt, sys; sys.exit(crypt.crypt(sys.argv[1], sys.argv[2]) != sys.argv[2])' "$ADMIN" "$RHASH" 2>/dev/null \
  && pass "root's password is the admin password (the PIN was refused)" || fail "root's password is not the admin password ($RHASH)"
has /var/lib/lpl && ! has /var/lib/lpl/first-start && ! has /var/lib/lpl/first-start-admin \
  && pass "first-start markers removed" || fail "first-start markers still there"
MID=$(dfs "cat /etc/machine-id")
[[ $MID =~ ^[0-9a-f]{32}$ ]] && pass "machine-id made on the first boot ($MID)" || fail "machine-id: '$MID'"
has /etc/ssh/ssh_host_ed25519_key && pass "SSH host keys made on the first boot" || fail "no SSH host keys"
UNITS_AFTER=$(units)
[ "$UNITS_BEFORE" = "$UNITS_AFTER" ] && pass "first boot enabled no unit (presets)" \
  || { fail "first boot changed the enabled units"; diff <(echo "$UNITS_BEFORE") <(echo "$UNITS_AFTER"); }
dfs "dump /var/log/journal/$MID/system.journal $DIR/system.journal" >/dev/null
grep -aq "PIN of phone set" "$DIR/system.journal" 2>/dev/null \
  && grep -aq "admin (root) password set" "$DIR/system.journal" \
  && pass "journal: lpl-first-start lines (PIN, admin password)" || fail "journal: lpl-first-start lines"
# the clock: the first boot's files are dated at or after the image's build (clock-epoch),
# not 2020 (the RTC) or systemd's own date; nothing could sync it
mt() { dfs "stat $1" | sed -n 's/^ *mtime: 0x\([0-9a-f]*\).*/\1/p'; }
E=$(mt /usr/lib/clock-epoch) M=$(mt /etc/machine-id); EPOCH=$((16#${E:-0})) MIDT=$((16#${M:-0}))
[ "$EPOCH" -gt 1764547200 ] && [ "$MIDT" -ge "$EPOCH" ] && [ "$MIDT" -lt $((EPOCH + 86400)) ] \
  && grep -aq "System time advanced to timestamp on /usr/lib/clock-epoch" "$DIR/system.journal" 2>/dev/null \
  && pass "clock at the first boot: from the build time (clock-epoch $(date -u -d @$EPOCH +%FT%TZ)), RTC 2020, no sync" \
  || fail "clock at the first boot: machine-id $(date -u -d @$MIDT +%FT%TZ), clock-epoch $(date -u -d @$EPOCH +%FT%TZ)"
dfs "stat /etc/localtime" | grep -q 'zoneinfo/America/New_York"' \
  && pass "first start: time zone asked after the admin password; a wrong name asked again; America/New_York set" \
  || fail "first start: time zone not set ($(dfs "stat /etc/localtime" | grep -o 'Fast link dest: .*'))"

# ---- 4. second boot ----
echo "Booting again..."
boot
keypad 120 second && pass "second boot: PIN pad (lock_on_start=yes)" || fail "second boot: no PIN pad"
type_ $'1111\n'; sleep 4
keypad 1 wrong && pass "second boot: a wrong PIN stays locked" || fail "second boot: a wrong PIN unlocked"
type_ "$PIN"$'\n'
nokeypad 20 unlocked2 && pass "second boot: the new PIN unlocks" || fail "second boot: the new PIN does not unlock"
halt

[ $FAILED -eq 0 ] && echo "ALL PASSED" || echo "SOME CHECKS FAILED (serial log: $DIR/serial.log)"
exit $FAILED
