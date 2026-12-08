#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Smoke test: boot the VM headless, check the session, save a screenshot.
# Keep it fast (a few minutes) and simple. Add a check when you add a verb/component.
set -uo pipefail
cd "$(dirname "$0")/.."

SSHBASE=(ssh -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
         -o ConnectTimeout=5 -o BatchMode=yes -o LogLevel=ERROR)
SSH=("${SSHBASE[@]}" phone@127.0.0.1)      # what is tested runs as the phone user
ROOT=("${SSHBASE[@]}" root@127.0.0.1)      # system changes, as the laptop makes them (ADR 0020)
# devconf SED-SCRIPT: change /etc/lpl/device.conf; sync: the VM may be killed any time
devconf() { "${ROOT[@]}" "sed -i '$1' /etc/lpl/device.conf && sync"; }
FAILED=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }
# json EXPR: JSON on stdin as d, passes if EXPR is true
json() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not ($1))"; }

if "${SSH[@]}" true 2>/dev/null; then
  echo "A VM is already running on port 2222 — stop it first." >&2; exit 2
fi

bash scripts/run-vm.sh --headless &
VM=$!
trap 'bash scripts/stop-vm.sh amd64 >/dev/null; kill $VM 2>/dev/null; wait $VM 2>/dev/null' EXIT

echo "Waiting for SSH..."
for _ in $(seq 1 60); do "${SSH[@]}" true 2>/dev/null && break; kill -0 $VM 2>/dev/null || break; sleep 2; done   # stop if QEMU died
"${SSH[@]}" true 2>/dev/null && pass "ssh" || { fail "ssh (see out/serial.log)"; exit 1; }
"${ROOT[@]}" 'sshd -T' | grep -qx 'passwordauthentication no' \
  && pass "sshd: keys only (no password login)" || fail "sshd: keys only (no password login)"
LC_PAPER=xx_XX.UTF-8 LANG=xx_XX.UTF-8 "${SSHBASE[@]}" -o SendEnv=LANG -o SendEnv=LC_PAPER phone@127.0.0.1 \
  '[ "$LANG" = C.UTF-8 ] && [ -z "${LC_PAPER:-}" ] && [ -z "$(perl -e 1 2>&1)" ]' \
  && pass "SSH: the client's locale isn't taken (C.UTF-8, no locale warnings)" || fail "SSH locale (AcceptEnv, /etc/default/locale)"
"${SSH[@]}" '. /etc/os-release; [ "$NAME" = "Linux Pocket Lab" ] && [ "$ID" = debian ] && [ "$VARIANT_ID" = lpl ] && case "$PRETTY_NAME" in "Linux Pocket Lab (Debian "*) ;; *) exit 1 ;; esac && [ "$(hostname)" = lpl ] && dpkg-divert --list /usr/lib/os-release | grep -q os-release.debian' \
  && pass "os-release: Linux Pocket Lab (ID debian, diverted), hostname lpl" || fail "os-release / hostname (image/os-release.sh, ADR 0025)"
# Which image this is (image/os-release.sh): in os-release, and the same in phonectl
IMAGE=$("${SSH[@]}" '. /etc/os-release; echo "$IMAGE_ID $IMAGE_VERSION $BUILD_ID"')
[[ $IMAGE =~ ^lpl-amd64\ ([0-9a-f]{40}(-dirty)?|unknown)\ ([0-9]+|local)$ ]] \
  && "${SSH[@]}" 'phonectl status --json' | python3 -c 'import json,sys; i=json.load(sys.stdin)["image"]; sys.exit([i["id"], i["version"], i["build_id"]] != sys.argv[1:])' $IMAGE \
  && pass "image identity: os-release and phonectl status agree ($IMAGE)" || fail "image identity: IMAGE_ID / IMAGE_VERSION / BUILD_ID: '$IMAGE' (make image?)"
"${SSH[@]}" '. /etc/os-release; for s in $VERSION_CODENAME $VERSION_CODENAME-updates $VERSION_CODENAME-security; do grep -q "^deb .* $s main" /etc/apt/sources.list || exit 1; done' \
  && pass "apt sources: release + -updates + -security" || fail "apt sources: release + -updates + -security (rootfs.yaml)"
"${SSH[@]}" 'apt-config dump Acquire::Retries' | grep -qx 'Acquire::Retries "3";' \
  && pass "apt retries 3 times" || fail "apt retries 3 times (80-lpl-retries)"
# The journal reaches the disk about every 30 s (crash evidence, TASKS CrashDump): ours is
# the last SyncIntervalSec= journald reads (cat-config lists files in the order applied).
"${SSH[@]}" '[ "$(systemd-analyze cat-config systemd/journald.conf | sed -n "s/^SyncIntervalSec=//p" | tail -n 1)" = 30s ] && systemctl is-active -q systemd-journald' \
  && pass "journald syncs to disk every 30 s" || fail "journald SyncIntervalSec=30s (journald.conf.d/lpl.conf)"
"${SSH[@]}" 'systemctl is-enabled -q systemd-timesyncd && for i in $(seq 1 30); do systemctl is-active -q systemd-timesyncd && exit 0; sleep 1; done; exit 1' \
  && pass "time sync: systemd-timesyncd enabled and running" || fail "time sync: systemd-timesyncd (ADR 0016)"
# Clock floor (image/first-boot-id.sh): empty, dated at the build, the clock not behind it
# (the clock really coming from it: make test-release boots with the RTC at 2020)
"${SSH[@]}" 'e=$(stat -c %Y /usr/lib/clock-epoch) && [ ! -s /usr/lib/clock-epoch ] && [ "$e" -gt 1764547200 ] && [ "$(date +%s)" -ge "$e" ]' \
  && pass "clock floor: /usr/lib/clock-epoch from the build ($("${SSH[@]}" 'date -u -r /usr/lib/clock-epoch +%FT%TZ'))" \
  || fail "clock floor: /usr/lib/clock-epoch (first-boot-id.sh)"
# Hardening sysctls (ADR 0022 note): TIOCSTI refused, ptrace only on own descendants
HOUT=$("${SSH[@]}" 'python3 -' < tests/hardening.py 2>&1) \
  && pass "hardening: TIOCSTI refused; ptrace of a non-descendant refused, of own child allowed (sysctl.d)" \
  || { fail "hardening sysctls (90-lpl-hardening.conf)"; echo "$HOUT"; }
"${ROOT[@]}" 'systemctl is-active -q systemd-sysctl && [ "$(sysctl -n kernel.yama.ptrace_scope dev.tty.legacy_tiocsti | tr "\n" " ")" = "1 0 " ]' \
  && pass "hardening: systemd-sysctl applied them (root sees the same)" || fail "hardening: systemd-sysctl"

"${SSH[@]}" 'for i in $(seq 1 30); do pgrep -x sway >/dev/null && exit 0; sleep 1; done; exit 1' \
  && pass "sway running" || fail "sway running (see ~/.cache/sway.log in VM)"
"${SSH[@]}" 'sleep 2; head -n 1 ~/.cache/sway.log | grep -Eq "^20[0-9]{2}-[0-9]{2}-[0-9]{2} [0-9:]{8} .* lpl session start" && ! grep -qi xwayland ~/.cache/sway.log' \
  && pass "sway.log: starts with the wall-clock time; no Xwayland error" || fail "sway.log header / xwayland disable"

"${SSH[@]}" 'for i in $(seq 1 15); do tmux has-session -t main 2>/dev/null && exit 0; sleep 1; done; exit 1' \
  && pass "tmux session main" || fail "tmux session main"

LOCKER='pgrep -f "^python3 /usr/share/lpl/lock.py" >/dev/null'
"${SSH[@]}" "grep -qx lock_on_start=no /etc/lpl/device.conf && ! $LOCKER" \
  && pass "dev VM boots unlocked (lock_on_start=no, AGENTS.md Safety)" || fail "dev VM boots unlocked (lock_on_start=no; left over from an aborted test?)"
# The PIN pad's timeout (lock_screen_timeout) would switch the screen off under the lock
# checks below: off here, on only in its own check; back to 30 at the end.
devconf '/^lock_screen_timeout=/d; $a lock_screen_timeout=0'

"${SSH[@]}" 'phonectl status --json' | python3 -m json.tool >/dev/null \
  && pass "phonectl status --json" || fail "phonectl status --json"
# Output scale (device audit): kernel arg lpl.scale (the VM's 2.5) wins, else device.conf
# scale=, else 1. session-files.sh run into a scratch home, with LPL_CMDLINE as the cmdline.
"${ROOT[@]}" 'cp -p /etc/lpl/device.conf /root/device.conf.keep'
"${SSH[@]}" 'T=$(mktemp -d); grep -q " scale 2.5$" ~/.config/lpl/output.conf \
  && HOME=$T LPL_CMDLINE=/dev/null sh /usr/share/lpl/session-files.sh && grep -q " scale 1$" $T/.config/lpl/output.conf; r=$?; rm -rf $T; exit $r' \
  && "${ROOT[@]}" 'sed -i "/^scale=/d" /etc/lpl/device.conf && echo scale=3 >> /etc/lpl/device.conf' \
  && "${SSH[@]}" 'T=$(mktemp -d); echo lpl.scale=1.5 > $T/c
  HOME=$T LPL_CMDLINE=/dev/null sh /usr/share/lpl/session-files.sh && grep -q " scale 3$" $T/.config/lpl/output.conf \
  && HOME=$T LPL_CMDLINE=$T/c sh /usr/share/lpl/session-files.sh && grep -q " scale 1.5$" $T/.config/lpl/output.conf; r=$?; rm -rf $T; exit $r' \
  && pass "output scale: lpl.scale wins, else device.conf scale=, else 1" || fail "output scale (session-files.sh)"
"${ROOT[@]}" 'cp -p /root/device.conf.keep /etc/lpl/device.conf && rm /root/device.conf.keep && sync'
# Shell history (ADR 0019): written while the shell still runs (a phone gets switched off
# with its shells open); checked again after the reboot below.
"${SSH[@]}" 'sed -i "/lpl-history-probe/d" ~/.bash_history 2>/dev/null; tmux new-window -d -t main -n hist
  sleep 1; tmux send-keys -t main:hist "echo lpl-history-probe \$HISTSIZE" Enter
  r=1; for i in $(seq 20); do grep -qx "echo lpl-history-probe \$HISTSIZE" ~/.bash_history && { tmux capture-pane -p -t main:hist | grep -qx "lpl-history-probe 100000" && r=0; break; }; sleep 0.25; done
  tmux kill-window -t main:hist; exit $r' \
  && pass "bash history: written after each command, HISTSIZE 100000" || fail "bash history (/usr/share/lpl/bashrc)"
# Time zone (ADR 0019): the image has the build machine's; phonectl changes it.
HOSTTZ=$(timedatectl show -p Timezone --value 2>/dev/null || echo Etc/UTC)
[ "$("${SSH[@]}" 'phonectl timezone')" = "$HOSTTZ" ] \
  && pass "image time zone = the build machine's" || fail "image time zone (want $HOSTTZ)"
"${SSH[@]}" 'phonectl timezone Asia/Tokyo >/dev/null && [ "$(date +%Z)" = JST ] && phonectl timezone --json | grep -q "JST" && ! phonectl timezone Nowhere/City 2>/dev/null && [ "$(phonectl timezone)" = Asia/Tokyo ]' \
  && pass "phonectl timezone NAME sets it; an unknown name is refused" || fail "phonectl timezone"
"${SSH[@]}" "phonectl timezone $HOSTTZ >/dev/null"
# SSH host keys (ADR 0019): made by lpl-ssh-keys when there are none (first boot).
"${ROOT[@]}" 'systemctl is-enabled -q lpl-ssh-keys && rm /etc/ssh/ssh_host_* && systemctl start lpl-ssh-keys && sshd -t && test -s /etc/ssh/ssh_host_ed25519_key' \
  && pass "no host keys: lpl-ssh-keys makes them" || fail "lpl-ssh-keys"
HOSTKEY=$("${SSH[@]}" 'sync; cat /etc/ssh/ssh_host_ed25519_key.pub')
# sudo (ADR 0020): root's password, every time; one command without it. The laptop
# administers as root over SSH, with the key only.
"${ROOT[@]}" 'test "$(id -u)" = 0 && sshd -T | grep -qxE "permitrootlogin (prohibit-password|without-password)" && grep -qx "PermitRootLogin prohibit-password" /etc/ssh/sshd_config.d/lpl.conf && visudo -cq && [ "$(stat -c %a /etc/sudoers.d/50-lpl)" = 440 ] && case "$(getent shadow root | cut -d: -f2)" in "*"*|"!"*) ;; *) false ;; esac' \
  && pass "root: SSH with the key only, no password in the image" || fail "root over SSH (ADR 0020)"
"${SSH[@]}" "! sudo -n true 2>/dev/null && sudo -n timedatectl set-timezone $HOSTTZ && ! sudo -n timedatectl set-timezone $HOSTTZ -H nobody@localhost 2>/dev/null && ! sudo -n timedatectl set-time 12:00 2>/dev/null && ! sudo -n rsync --version >/dev/null 2>&1" \
  && pass "sudo without a password: timedatectl set-timezone ZONE, nothing near it" || fail "sudo allowlist (sudoers.d/50-lpl)"
# ADR 0021: exactly three systemctl commands (used for real below: restart, suspend)
"${SSH[@]}" 'sudo -n -l | grep -qx " *(root) NOPASSWD: /usr/bin/systemctl suspend, /usr/bin/systemctl reboot, /usr/bin/systemctl poweroff" \
  && [ "$(sudo -n -l | grep -c NOPASSWD)" = 4 ] && for c in "reboot --help" "poweroff --help" "suspend --help" "restart ssh" "status ssh"; do ! sudo -n /usr/bin/systemctl $c >/dev/null 2>&1 || exit 1; done' \
  && pass "sudo without a password: systemctl suspend | reboot | poweroff, no arguments added" || fail "sudo power rules (ADR 0021)"
# ADR 0022: the first-start helper, without a password, does nothing after the first start
"${SSH[@]}" 'H=/usr/share/lpl/first-start.py; echo 25802580 | sudo -n $H pin 2>/dev/null; a=$?
  echo adminpass1 | sudo -n $H admin 2>/dev/null; b=$?
  [ $a = 3 ] && [ $b = 3 ] && ! echo 25802580 | sudo -n $H x 2>/dev/null && ! sudo -n $H 2>/dev/null </dev/null \
  && [ ! -e /var/lib/lpl/first-start ] && [ ! -e /var/lib/lpl/first-start-admin ]' \
  && pass "sudo without a password: first-start.py pin | admin, refuses when it isn't a first start" || fail "first-start helper (ADR 0022)"
# machine-id made on the first boot (all images, ADR 0022): systemd's own wizard masked
"${ROOT[@]}" 'grep -qxE "[0-9a-f]{32}" /etc/machine-id && [ "$(systemctl is-enabled systemd-firstboot.service)" = masked ] \
  && grep -qx "disable \*" /etc/systemd/system-preset/00-lpl.preset \
  && { [ ! -e /var/lib/dbus/machine-id ] || [ "$(cat /var/lib/dbus/machine-id)" = "$(cat /etc/machine-id)" ]; }' \
  && pass "machine-id made on the first boot; systemd-firstboot masked, no preset enabling" || fail "first-boot machine-id (image/first-boot-id.sh)"
"${SSH[@]}" '! id -nG | grep -qwE "input|video" && ls /dev/input/event* >/dev/null && for d in /dev/input/event*; do [ ! -r $d ] || exit 1; done' \
  && pass "phone is not in input or video: can't read the input devices" || fail "phone's groups (ADR 0020)"
# a root password for this run only (taken away again after the Wi-Fi test)
PW=lpl-smoke-root-$$
"${ROOT[@]}" "echo 'root:$PW' | chpasswd && faillock --user root --reset"
"${SSH[@]}" "echo '$PW' | sudo -S -p '' true 2>/dev/null && ! sudo -n true 2>/dev/null && ! echo 1234 | sudo -S -p '' true 2>/dev/null" \
  && pass "sudo: root's password (not the PIN), asked every time" || fail "sudo password (rootpw, timestamp_timeout=0)"
"${SSH[@]}" "for i in 1 2 3 4; do echo wrong\$i | sudo -S -p '' true 2>/dev/null; done; ! echo '$PW' | sudo -S -p '' true 2>/dev/null" \
  && "${ROOT[@]}" true && pass "sudo: refused after 5 wrong passwords; root over SSH unaffected" || fail "sudo rate limit (pam.d/lpl-sudo)"
"${ROOT[@]}" 'faillock --user root --reset' && "${SSH[@]}" "echo '$PW' | sudo -S -p '' true 2>/dev/null" \
  && pass "faillock --reset (as root) lifts it" || fail "faillock reset"
# Firewall (ADR 0024): loaded at boot, state for phone without root, and what gets in.
fwjson() { "$@" 'phonectl firewall status --json'; }
FWSUM=$(fwjson "${ROOT[@]}" | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["checksum"] if d["loaded"] and d["enabled"] and d["source"] == "kernel" else "")')
"${ROOT[@]}" 'systemctl is-active -q nftables && t=$(nft list table inet lpl) && grep -q "hook input priority filter; policy drop;" <<<"$t" && grep -q "hook forward priority filter; policy drop;" <<<"$t"' \
  && fwjson "${SSH[@]}" | json "d['loaded'] and d['enabled'] and d['source'] == 'record' and d['checksum'] == '$FWSUM'" \
  && pass "firewall: table inet lpl loaded at boot (input, forward: drop); phonectl firewall status as phone" \
  || { fail "firewall loaded after boot"; "${ROOT[@]}" 'systemctl status nftables --no-pager; cat /run/lpl-firewall.json'; }
"${ROOT[@]}" 'systemctl stop nftables' && fwjson "${SSH[@]}" | json "d['loaded'] is False and d['checksum'] is None" \
  && "${SSH[@]}" 'phonectl firewall status' | grep -q 'NOT loaded' && "${ROOT[@]}" 'systemctl start nftables' \
  && fwjson "${SSH[@]}" | json "d['loaded'] and d['checksum'] == '$FWSUM'" \
  && pass "firewall status follows the service: stopped = not loaded, started = the same checksum" \
  || { fail "firewall status after stop / start"; "${ROOT[@]}" 'systemctl start nftables'; }
"${ROOT[@]}" 'cat > /tmp/firewall.sh' < tests/firewall.sh
"${ROOT[@]}" 'cat > /tmp/lpl-10-usb0.network' < image/devices/oneplus-enchilada/overlay/etc/systemd/network/10-usb0.network
FWNET=$("${ROOT[@]}" -n 'timeout 90 bash /tmp/firewall.sh' 2>&1) || FAILED=1
echo "$FWNET" | grep -E '^(PASS|FAIL) '
echo "$FWNET" | grep -q 'PASS  firewall: usb0: networkd' || { echo "$FWNET" | grep -vE '^(PASS|FAIL) '; fail "firewall (tests/firewall.sh)"; }

# make sync TARGET=phone (scripts/sync-overlay.sh) against this VM: the firewall goes in
# on trial and stays only if a new SSH connection confirms it. From a copy of the
# checkout, whose rules the test changes; the trial lasts 8 s instead of 60.
FWT=$(mktemp -d); cp -r scripts "$FWT/"; mkdir "$FWT/image"; cp -r image/overlay "$FWT/image/"
RULES="$FWT/image/overlay/etc/nftables.conf"
phonesync() {     # phonesync apply|rollback
  LPL_SSHOPTS="-p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes -o ConnectTimeout=4" \
    LPL_FIREWALL_REVERT=8 bash "$FWT/scripts/sync-overlay.sh" "$1" root@127.0.0.1 > "$FWT/log" 2>&1
}
installed() { "${ROOT[@]}" 'cat /etc/nftables.conf' | cmp -s - "$1"; }
backups() { "${ROOT[@]}" 'ls /var/lib/lpl/sync-backup 2>/dev/null | wc -l'; }
sed -i 's/^\(\s*\)iifname "en\*" tcp dport 22 accept$/&\n\1iifname "lpltest0" tcp dport 22 accept/' "$RULES"
cp "$RULES" "$FWT/good.conf"
N=$(backups)
DRY_RUN=1 phonesync apply && grep -q '^firewall    etc/nftables.conf (loaded on trial' "$FWT/log" \
  && grep -q 'dry run' "$FWT/log" && installed image/overlay/etc/nftables.conf && [ "$(backups)" = "$N" ] \
  && fwjson "${SSH[@]}" | json "d['checksum'] == '$FWSUM'" \
  && pass "sync (phone path), DRY_RUN=1: lists the firewall, checks it with nft -c, changes nothing" \
  || { fail "sync DRY_RUN with new firewall rules"; cat "$FWT/log"; }
echo 'table inet lpl { chain input { nonsense } }' > "$RULES"
! phonesync apply && grep -q 'does not pass nft -c on the target; nothing changed' "$FWT/log" \
  && installed image/overlay/etc/nftables.conf && [ "$(backups)" = "$N" ] \
  && pass "sync: rules that fail nft -c are refused, nothing changed" || { fail "sync with broken rules"; cat "$FWT/log"; }
grep -v 'iifname "en\*"' image/overlay/etc/nftables.conf > "$RULES"      # no SSH on the VM's network
phonesync apply; r=$?
for _ in $(seq 20); do "${ROOT[@]}" true 2>/dev/null && break; sleep 1; done
[ $r != 0 ] && grep -q 'NOT confirmed, no new SSH connection got through' "$FWT/log" \
  && installed image/overlay/etc/nftables.conf && fwjson "${ROOT[@]}" | json "d['checksum'] == '$FWSUM'" \
  && "${ROOT[@]}" '[ ! -e /run/lpl-firewall/pending.json ] && journalctl -q -t lpl-firewall | grep -q "previous rules restored"' \
  && pass "sync: rules that lock SSH out are undone by themselves; the old file stays" \
  || { fail "sync with rules that lock SSH out"; cat "$FWT/log"; }
sleep 1; cp "$FWT/good.conf" "$RULES"
phonesync apply && grep -q 'firewall: loaded, confirmed over a new connection' "$FWT/log" && installed "$RULES" \
  && sleep 9 && "${ROOT[@]}" 'nft list table inet lpl | grep -q lpltest0 && systemctl is-active -q nftables' \
  && fwjson "${SSH[@]}" | json "d['loaded'] and d['checksum'] != '$FWSUM'" \
  && pass "sync: good rules confirmed over a new connection, installed, still there after the trial time" \
  || { fail "sync with new rules"; cat "$FWT/log"; }
phonesync rollback && grep -q 'previous rules loaded and confirmed' "$FWT/log" && installed image/overlay/etc/nftables.conf \
  && fwjson "${SSH[@]}" | json "d['loaded'] and d['enabled'] and d['checksum'] == '$FWSUM'" \
  && pass "rollback: the previous rules, confirmed the same way" || { fail "firewall rollback"; cat "$FWT/log"; }
# a system that never had the firewall on (the phone's first sync), and one without nft
sleep 1; cp image/overlay/etc/nftables.conf "$RULES"
"${ROOT[@]}" 'systemctl disable -q --now nftables' && phonesync apply \
  && fwjson "${SSH[@]}" | json "d['loaded'] and d['enabled']" && phonesync rollback \
  && fwjson "${SSH[@]}" | json "not d['loaded'] and not d['enabled']" && installed image/overlay/etc/nftables.conf \
  && pass "first firewall sync switches it on at boot; its rollback switches it off again" \
  || { fail "first firewall sync / rollback"; cat "$FWT/log"; }
"${ROOT[@]}" 'mount --bind /dev/null /usr/sbin/nft'
DRY_RUN=1 phonesync apply && grep -q '^firewall    SKIPPED: nftables is not installed' "$FWT/log" \
  && pass "sync without nftables on the target: firewall skipped, and says so" || { fail "sync without nft"; cat "$FWT/log"; }
"${ROOT[@]}" 'umount /usr/sbin/nft; systemctl enable -q --now nftables; rm -rf /var/lib/lpl/sync-backup; sync'
rm -rf "$FWT"
fwjson "${SSH[@]}" | json "d['loaded'] and d['enabled'] and d['checksum'] == '$FWSUM'" || fail "firewall not restored after the sync tests"

# Mobile data, SMS, SIM PIN (ADR 0023, tests/modem.sh): who may do what with ModemManager
# and polkit, the root helper, the SMS watcher and data on / off against a virtual and a
# mock modem.
"${ROOT[@]}" 'cat > /tmp/modem.sh' < tests/modem.sh
"${ROOT[@]}" 'cat > /tmp/fake-modem.py && chmod 0644 /tmp/fake-modem.py' < tests/fake-modem.py
"${ROOT[@]}" 'cat > /tmp/pty-answers.py && chmod 0644 /tmp/pty-answers.py' < tests/pty-answers.py
MODEM=$("${ROOT[@]}" -n 'timeout 420 bash /tmp/modem.sh' 2>&1) || FAILED=1
echo "$MODEM" | grep -E '^(PASS|FAIL) '
echo "$MODEM" | grep -q '^PASS  modem: no PIN asked for' && ! echo "$MODEM" | grep -q '^FAIL ' \
  || { echo "$MODEM" | grep -vE '^PASS '; fail "mobile data (tests/modem.sh)"; }

# Wi-Fi: iwd runs, the VM has no radio yet -> available=false; then a real scan /
# connect / DHCP against an iwd access point on mac80211_hwsim radios (tests/wifi-hwsim.sh).
"${SSH[@]}" 'systemctl is-active -q iwd && phonectl wifi status --json' | python3 -c 'import json,sys; sys.exit(json.load(sys.stdin)["available"] is not False)' \
  && pass "iwd running; phonectl wifi status --json (no radio: available=false)" || fail "iwd running; phonectl wifi status --json"
"${ROOT[@]}" 'cat > /tmp/wifi-hwsim.sh' < tests/wifi-hwsim.sh
"${ROOT[@]}" 'cat > /tmp/pty-answers.py && chmod 0644 /tmp/pty-answers.py' < tests/pty-answers.py
WIFI=$("${ROOT[@]}" -n "timeout 120 bash /tmp/wifi-hwsim.sh" 2>&1) || FAILED=1
# SSH keys for phone (ADR 0022) in root's /etc/ssh/authorized_keys/phone; changes ask for
# the admin (root) password. The key "account" is a file (LPL_SSH_KEYS_URL), not GitHub.
"${ROOT[@]}" 'cat > /tmp/ssh-pair.sh' < scripts/ssh-pair.sh
"${ROOT[@]}" 'set -e; rm -f /tmp/lpl-k /tmp/lpl-k.pub /tmp/lpl-k2 /tmp/lpl-k2.pub /etc/ssh/authorized_keys/phone
  ssh-keygen -q -t ed25519 -N "" -C test-key -f /tmp/lpl-k; ssh-keygen -q -t ed25519 -N "" -C laptop -f /tmp/lpl-k2
  ssh-keygen -q -t rsa -b 1024 -N "" -f /tmp/lpl-rsa1024 2>/dev/null || true
  cp /tmp/lpl-k.pub /tmp/lpl-keys-tester; chmod 0644 /tmp/lpl-keys-tester /tmp/lpl-k2.pub
  H=/usr/share/lpl/ssh-keys.py
  [ "$($H parse < /tmp/lpl-k.pub | python3 -c "import json,sys; print(json.load(sys.stdin)[\"keys\"][0][\"fingerprint\"])")" = "$(ssh-keygen -lf /tmp/lpl-k.pub | cut -d" " -f2)" ]
  printf "%s\n" "garbage AAAA" "command=\"x\" $(cat /tmp/lpl-k.pub)" "$(cat /tmp/lpl-rsa1024.pub 2>/dev/null || echo ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAAAgQ== x)" \
    | $H parse | python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not (d[\"keys\"] == [] and len(d[\"errors\"]) == 3))"
  ! echo x | runuser -u phone -- $H add gh:x 2>/dev/null' \
  && pass "ssh-keys.py: fingerprints as ssh-keygen; garbage, options and 1024-bit RSA refused; add needs root" \
  || fail "ssh-keys.py parse (ADR 0022)"
"${ROOT[@]}" "runuser -u phone -- env HOME=/home/phone LPL_SSH_KEYS_URL='file:///tmp/lpl-keys-{}' python3 /tmp/pty-answers.py \
    '[y/N]' y \"root's password (add SSH keys)\" '$PW' -- phonectl ssh import gh:tester >/tmp/lpl-ssh.log 2>&1
  [ \"\$(stat -c '%a %U' /etc/ssh/authorized_keys/phone)\" = '644 root' ] && grep -q ' gh:tester test-key' /etc/ssh/authorized_keys/phone \
  && ssh -i /tmp/lpl-k -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null phone@127.0.0.1 true 2>/dev/null \
  && runuser -u phone -- phonectl ssh keys --json | grep -q test-key" \
  && pass "phonectl ssh import gh:USER: shown, confirmed, admin password; the key logs in" \
  || { fail "phonectl ssh import"; "${ROOT[@]}" 'cat /tmp/lpl-ssh.log'; }
"${ROOT[@]}" "FP=\$(ssh-keygen -lf /tmp/lpl-k.pub | cut -d' ' -f2)
  runuser -u phone -- env HOME=/home/phone python3 /tmp/pty-answers.py \"root's password (remove\" '$PW' -- phonectl ssh remove \$FP >/tmp/lpl-ssh.log 2>&1
  ! grep -q test-key /etc/ssh/authorized_keys/phone \
  && ! ssh -i /tmp/lpl-k -o BatchMode=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null phone@127.0.0.1 true 2>/dev/null" \
  && pass "phonectl ssh remove: the key no longer logs in" || { fail "phonectl ssh remove"; "${ROOT[@]}" 'cat /tmp/lpl-ssh.log'; }
# Pairing: a veth pair stands in for the USB link ("usb0", as the firewall knows it: phone
# 10.66.0.1, "laptop" 10.66.0.2 in a network namespace). A key sent from the phone itself
# is ignored.
"${ROOT[@]}" "ip netns add lplpair && ip link add usb0 type veth peer name lplpeer && ip link set lplpeer netns lplpair
  ip addr add 10.66.0.1/24 dev usb0 && ip link set usb0 up
  ip -n lplpair addr add 10.66.0.2/24 dev lplpeer && ip -n lplpair link set lplpeer up && ip -n lplpair link set lo up
  runuser -u phone -- env HOME=/home/phone python3 /tmp/pty-answers.py \"root's password (SSH pairing\" '$PW' '[y/N]' y -- phonectl ssh pair >/tmp/lpl-pair.log 2>&1 &
  for i in \$(seq 1 40); do ss -ltn | grep -q '10.66.0.1:2223' && break; sleep 0.25; done
  timeout 3 bash -c 'exec 3<>/dev/tcp/10.66.0.1/2223 && cat /tmp/lpl-k.pub >&3 && read -r -t 2 a <&3; [ -z \"\$a\" ]' 2>/dev/null \
    || { echo 'a key from the phone itself got an answer'; exit 1; }
  ip netns exec lplpair timeout 30 bash /tmp/ssh-pair.sh /tmp/lpl-k2.pub >/tmp/lpl-pair-laptop.log 2>&1; r=\$?; wait
  [ \$r = 0 ] && grep -q 'Phone: added' /tmp/lpl-pair-laptop.log && grep -q ' laptop\$' /etc/ssh/authorized_keys/phone && ! grep -q test-key /etc/ssh/authorized_keys/phone \
  && ! ss -ltn | grep -q ':2223 ' && journalctl -q -t lpl-ssh | grep -q 'key added for phone'" \
  && pass "phonectl ssh pair: USB link only, one key, confirmed, then off (laptop: make pair)" \
  || { fail "phonectl ssh pair"; "${ROOT[@]}" 'cat /tmp/lpl-pair.log /tmp/lpl-pair-laptop.log'; }
"${ROOT[@]}" 'ip netns del lplpair; ip link del usb0 2>/dev/null; rm -f /etc/ssh/authorized_keys/phone /tmp/lpl-k* /tmp/lpl-rsa1024*; sync'
"${ROOT[@]}" "usermod -p '*' root && faillock --user root --reset && sync"
echo "$WIFI" | grep -E '^(PASS|FAIL) '
echo "$WIFI" | grep -q '^PASS  wifi: connected with an IPv4' || { echo "$WIFI" | grep -vE '^(PASS|FAIL) '; fail "wifi (tests/wifi-hwsim.sh)"; }

# SSH over USB (OnePlus 6 gadget script) on a fake controller (tests/usb-gadget.sh).
"${ROOT[@]}" 'cat > /tmp/usb-gadget-under-test.sh' < image/devices/oneplus-enchilada/overlay/usr/share/lpl/usb-gadget.sh
"${ROOT[@]}" 'cat > /tmp/usb-gadget.sh' < tests/usb-gadget.sh
USB=$("${ROOT[@]}" -n 'timeout 60 bash /tmp/usb-gadget.sh' 2>&1) || FAILED=1
echo "$USB" | grep -E '^(PASS|FAIL) '
echo "$USB" | grep -q '^PASS  usb: stop removes it' || { echo "$USB" | grep -vE '^(PASS|FAIL) '; fail "usb gadget (tests/usb-gadget.sh)"; }
# netconsole (OnePlus 6 dev images) over that gadget to a listener in a namespace
# (tests/netconsole.sh; the listener is the laptop's, scripts/netconsole-listen.py).
"${ROOT[@]}" 'cat > /tmp/netconsole-under-test.sh' < image/devices/oneplus-enchilada/overlay-dev/usr/share/lpl/netconsole.sh
"${ROOT[@]}" 'cat > /tmp/netconsole-listen.py' < scripts/netconsole-listen.py
"${ROOT[@]}" 'cat > /tmp/netconsole.sh' < tests/netconsole.sh
NC=$("${ROOT[@]}" -n 'timeout 90 bash /tmp/netconsole.sh' 2>&1) || FAILED=1
echo "$NC" | grep -E '^(PASS|FAIL) '
echo "$NC" | grep -q '^PASS  netconsole: off: gadget stop removes it again' || { echo "$NC" | grep -vE '^(PASS|FAIL) '; fail "netconsole (tests/netconsole.sh)"; }

# Remote screen: wayvnc on the built-in output, 127.0.0.1 only (reached via ssh -L), off again.
"${SSH[@]}" 'phonectl vnc on >/dev/null && phonectl vnc status --json && phonectl display internal' | python3 -c '
import json, sys
d = json.JSONDecoder(); text = sys.stdin.read(); st, end = d.raw_decode(text)
sys.exit(not (st["running"] and st["listening"] == ["127.0.0.1"] and st["output"] == text[end:].strip()))' \
  && pass "phonectl vnc on: built-in output, listening on 127.0.0.1 only" || fail "phonectl vnc on: built-in output, 127.0.0.1 only"
"${SSH[@]}" 'python3 -c "import socket; print(socket.create_connection((\"127.0.0.1\", 5900), 3).recv(12).decode().strip())"' \
  | grep -qx 'RFB 003.008' && pass "vnc: RFB server answers on localhost:5900" || fail "vnc: RFB server answers on localhost:5900"
"${SSH[@]}" 'phonectl vnc off && phonectl vnc status --json' \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(d["running"] or d["listening"] != [])' \
  && pass "phonectl vnc off: port closed" || fail "phonectl vnc off: port closed"
# User images leave wayvnc out (ADR 0015): hide the binary for a moment, expect the hint.
"${ROOT[@]}" 'mount --bind /dev/null /usr/bin/wayvnc'
"${SSH[@]}" 'phonectl vnc on 2>&1; phonectl vnc status --json' \
  | python3 -c '
import json, sys
text = sys.stdin.read(); i = text.index("{"); st = json.loads(text[i:])
sys.exit(not ("sudo apt install wayvnc" in text[:i] and st["installed"] is False and not st["running"]))' \
  && pass "vnc without wayvnc: install hint, installed=false" || fail "vnc without wayvnc: install hint, installed=false"
"${ROOT[@]}" 'umount /usr/bin/wayvnc'

# VNC and the lock screen (ADR 0012/0015). Default vnc_while_locked=no: locking stops VNC
# and it can't be started while locked. Unlock with the PIN through the VM keyboard (QMP).
"${SSH[@]}" "phonectl vnc on >/dev/null && phonectl lock 2>/dev/null && $LOCKER && ! phonectl vnc on 2>/dev/null && phonectl vnc status --json" \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(d["running"] or d["listening"] != [])' \
  && pass "locking stops VNC; vnc on refused while locked (vnc_while_locked=no)" || fail "locking stops VNC (vnc_while_locked=no)"
python3 tests/qmp.py type $'1234\n'
"${SSH[@]}" "for i in \$(seq 1 16); do $LOCKER || exit 0; sleep 0.5; done; exit 1" \
  && pass "unlocked (PIN via the VM keyboard)" || fail "unlock after the VNC lock check"
# vnc_while_locked=yes (for this test only): keys typed over VNC (tests/vnc-type.py, an
# RFB client in the VM) reach the PIN pad, never the session behind it. Control first:
# unlocked, the same typing shows up in the terminal, so a leak would be seen.
"${SSH[@]}" 'cat > /tmp/vnc-type.py' < tests/vnc-type.py
"${ROOT[@]}" 'echo vnc_while_locked=yes >> /etc/lpl/device.conf && sync' && "${SSH[@]}" 'phonectl vnc on >/dev/null'
"${SSH[@]}" 'python3 /tmp/vnc-type.py lplvncok && sleep 0.5 && phonectl screen | grep -q lplvncok; r=$?; python3 /tmp/vnc-type.py "{Ctrl-c}"; exit $r' \
  && pass "VNC typing reaches the terminal while unlocked (control)" || fail "VNC typing reaches the terminal while unlocked (control)"
"${SSH[@]}" "phonectl lock && $LOCKER && phonectl vnc status --json | python3 -c 'import json,sys; sys.exit(not json.load(sys.stdin)[\"running\"])' \
  && python3 /tmp/vnc-type.py lplvncleak && sleep 1 && ! phonectl screen | grep -q lplvncleak && $LOCKER" \
  && pass "locked with VNC on: typed text never reaches the session" || fail "locked with VNC on: typed text reached the session (or setup failed)"
"${SSH[@]}" "python3 /tmp/vnc-type.py '{Escape}' 1234 '{Enter}'; for i in \$(seq 1 16); do $LOCKER || exit 0; sleep 0.5; done; exit 1" \
  && "${SSH[@]}" '! phonectl screen | grep -q lplvncleak' \
  && pass "PIN typed over VNC unlocks (input went to the PIN pad only)" || fail "PIN typed over VNC unlocks"
"${SSH[@]}" 'phonectl vnc off'; devconf '/^vnc_while_locked=yes$/d'

"${SSH[@]}" 'phonectl status --json' \
  | python3 -c 'import json,sys; sys.exit(not any(o["mode"] == "1080x2280" for o in json.load(sys.stdin)["outputs"]))' \
  && pass "output 1080x2280 (phone-shaped)" || fail "output 1080x2280 (phone-shaped; is QEMU's default VGA back?)"

"${SSH[@]}" 'phonectl display list --json' \
  | python3 -c 'import json,sys; o=json.load(sys.stdin); sys.exit(not (o and sum(x["internal"] for x in o) == 1))' \
  && pass "phonectl display list --json (>= 1 output, 1 internal)" || fail "phonectl display list --json"

# Layout (ADR 0017): nav bar 36 px at the bottom, keyboard 280 px above it, status bar
# notch_height px at the top (0 in the VM). tests/geo.py waits for each condition.
geo() { "${SSH[@]}" "python3 - '$1'" < tests/geo.py; }
BARS='pgrep -f "^python3 /usr/share/lpl/bars.py" >/dev/null'
geo 'ws["1"]["y"] == 0 and ws["1"]["height"] == H - 36' && "${SSH[@]}" "$BARS" \
  && pass "nav bar reserves the bottom (no status bar with notch_height=0)" || fail "nav bar (~/.cache/lpl-bars.log in VM)"
devconf 's/^notch_height=.*/notch_height=32/' && "${SSH[@]}" 'phonectl bar restart'
geo 'ws["1"]["y"] == 32 and ws["1"]["height"] == H - 68' \
  && pass "notch_height=32: status bar on top, windows start below it" || fail "status bar (notch_height=32)"
mkdir -p out/screenshots
"${SSH[@]}" 'sleep 1.5; phonectl screenshot -' > out/screenshots/statusbar.png
"${SSH[@]}" 'phonectl bar status --json' \
  | python3 -c 'import json,sys; b=json.load(sys.stdin); sys.exit(not (b["running"] and b["notch_height"] == 32 and b["time"] and "available" in b["wifi"]))' \
  && pass "phonectl bar status --json" || fail "phonectl bar status --json"
# phonectl battery: the VM has none; a made-up gauge (the phone's bq27411 values of
# 2026-12-02) and a sample 26 min old: the average from charge_now, time left from it
"${SSH[@]}" 'phonectl battery --json | grep -q "\"available\": false" && phonectl battery | grep -qx "battery: none"
  F=/tmp/lpl-ps/bq27411-0; mkdir -p $F && cd $F && echo Battery > type && echo Discharging > status && echo 86 > capacity
  echo 3880000 > voltage_now; echo 565000 > current_now; echo 2595000 > charge_now; echo 2959000 > charge_full
  echo 3240000 > charge_full_design; export LPL_POWER_SUPPLY=/tmp/lpl-ps S=$XDG_RUNTIME_DIR/lpl-battery.json; rm -f $S
  phonectl battery --json | python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not (d[\"current_ma\"] == -565 and d[\"average_ma\"] is None and d[\"time_left_from\"] == \"now\" and d[\"health_percent\"] == 91))" \
  && python3 -c "import json,sys,time; n=time.clock_gettime(time.CLOCK_BOOTTIME); json.dump([[n-1560,2745000,\"Discharging\"],[n-300,2610000,\"Discharging\"]], open(sys.argv[1],\"w\"))" $S \
  && phonectl battery --json | python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not (d[\"average_ma\"] == -346 and d[\"average_minutes\"] == 26 and d[\"time_left_h\"] == 7.5 and d[\"time_left_from\"] == \"average\" and d[\"power_w\"] == 2.19))" \
  && phonectl battery | grep -qx "average: -346 mA over 26 min (charge counter)"; R=$?; rm -rf /tmp/lpl-ps $S; exit $R' \
  && pass "phonectl battery [--json]: none in the VM; a gauge: now, average from charge_now, time left" || fail "phonectl battery"
devconf 's/^notch_height=.*/notch_height=0/' && "${SSH[@]}" 'phonectl bar restart'
geo 'ws["1"]["y"] == 0 and ws["1"]["height"] == H - 36' || fail "status bar off again"

"${SSH[@]}" 'phonectl app list' | grep -q shell \
  && pass "app manifests" || fail "app manifests"

# Agent context (ADR 0020): the manual, every file it points to under /usr/share/lpl
# and /etc/lpl, and the entry files of user phone.
"${SSH[@]}" 'm=/usr/share/lpl/agents/AGENTS.md; test -s $m && test -s ~/AGENTS.md && grep -qx "@$m" ~/AGENTS.md \
  && [ -L ~/CLAUDE.md ] && [ "$(readlink -f ~/CLAUDE.md)" = "$HOME/AGENTS.md" ] \
  && for f in $(grep -ohE "(/usr/share/lpl|/etc/lpl)/[A-Za-z0-9_./-]*[A-Za-z0-9]" /usr/share/lpl/agents/*.md | sort -u); do test -e "$f" || { echo "missing: $f" >&2; exit 1; }; done' \
  && pass "agent manual + ~/AGENTS.md; ~/CLAUDE.md resolves to it" || fail "agent context (ADR 0020)"

mkdir -p out/screenshots
"${SSH[@]}" 'phonectl screenshot -' > out/screenshots/smoke.png && [ -s out/screenshots/smoke.png ] \
  && pass "screenshot -> out/screenshots/smoke.png" || fail "screenshot"

# Notifications (mako): phonectl notify, then makoctl must list it.
"${SSH[@]}" 'phonectl notify "Smoke test" "Notification from tests/smoke.sh" >/dev/null && makoctl list | grep -q "Smoke test"' \
  && pass "phonectl notify (makoctl list)" || fail "phonectl notify (is mako running?)"
"${SSH[@]}" 'sleep 0.5; phonectl screenshot -; phonectl notify dismiss --all' > out/screenshots/notify.png && [ -s out/screenshots/notify.png ] \
  && pass "screenshot -> out/screenshots/notify.png" || fail "notify screenshot"

# Browser overlay (ADR 0010, 0017): open a page, the window fills the space above the nav bar.
"${SSH[@]}" 'phonectl kbd hide; phonectl browser open about:blank' \
  && geo 'b["workspace"] == "web" and b["visible"] and b["y"] == 0 and b["height"] == H - 36' \
  && pass "phonectl browser open (overlay: full height above the nav bar)" || fail "phonectl browser open"
"${SSH[@]}" 'sleep 2; phonectl screenshot -' > out/screenshots/browser.png && [ -s out/screenshots/browser.png ] \
  && pass "screenshot -> out/screenshots/browser.png" || fail "browser screenshot"

"${SSH[@]}" 'phonectl browser status --json' \
  | python3 -c 'import json,sys; b=json.load(sys.stdin); sys.exit(not (b["running"] and b["mode"] == "overlay" and b["pid"]))' \
  && pass "phonectl browser status --json" || fail "phonectl browser status --json"
"${SSH[@]}" 'phonectl kbd show' && geo 'b["height"] == H - 36 - 280' \
  && pass "keyboard shown: the browser shrinks to the space above it" || fail "browser resizes with the keyboard"
"${SSH[@]}" 'sleep 1; phonectl screenshot -' > out/screenshots/browser-kbd.png
# Real taps on the bottom row (QMP tablet): the nav bar is at the very bottom, on top,
# and works with the keyboard and the browser open. Buttons: 6 equal columns.
H=$("${SSH[@]}" 'phonectl screenshot - | head -c 24 | od -An -tu1 -j20 -N4' | awk '{print ($1*16777216+$2*65536+$3*256+$4)/2.5}')
navtap() { python3 tests/qmp.py tap "$(awk "BEGIN{print ($1-0.5)/6}")" "$(awk "BEGIN{print ($H-18)/$H}")"; }
navtap 5; geo 'b["height"] == H - 36 and ws["web"]["height"] == H - 36' \
  && pass "tap ⌨ below the keyboard: it closes, the browser grows back" || fail "nav bar tap closes the keyboard"
navtap 4; geo 'not b["visible"] and b["workspace"] == "web"' \
  && pass "tap ⊕: browser overlay hidden" || fail "nav bar tap hides the browser"
navtap 4; geo 'b["visible"]' && pass "tap ⊕: browser overlay shown again" || fail "nav bar tap shows the browser"
"${SSH[@]}" 'phonectl browser window; phonectl kbd show' \
  && geo 'b["workspace"] == "1" and b["visible"] and b["height"] == H - 36 - 280' \
  && pass "window mode: tiled next to the terminal, resizes with the keyboard" || fail "browser window mode"
"${SSH[@]}" 'phonectl kbd hide; phonectl browser toggle' && geo 'b["workspace"] == "web" and not b["visible"]' \
  && pass "browser toggle from window mode: overlay again, hidden" || fail "browser window -> overlay"

# Nav bar feel: a press flashes orange (made long here, to catch it in a screenshot).
# orange N: true if button N (1-6) has orange pixels (grim crop of the button).
orange() { "${SSH[@]}" "export XDG_RUNTIME_DIR=/run/user/\$(id -u); export WAYLAND_DISPLAY=\$(ls \$XDG_RUNTIME_DIR | grep -m1 '^wayland-[0-9]*$')
  grim -t ppm -g \"$((($1 - 1) * 72)),$(awk "BEGIN{print int($H)-36}") 72x36\" - | python3 -c 'import sys; d=sys.stdin.buffer.read().split(b\"\\n\",3)[3]; sys.exit(not sum(d[i]>180 and 60<d[i+1]<180 and d[i+2]<60 for i in range(0,len(d),3))>40)'"; }
devconf 's/^nav_flash_ms=.*/nav_flash_ms=4000/' && "${SSH[@]}" 'phonectl bar restart'
geo 'ws["1"]["height"] == H - 36'; sleep 2
! orange 6 && navtap 6 && sleep 0.3 && orange 6 && sleep 4.5 && ! orange 6 \
  && pass "nav button flashes orange on a press, then back" || fail "nav button flash"
devconf 's/^nav_flash_ms=.*/nav_flash_ms=150/' && "${SSH[@]}" 'phonectl bar restart'
geo 'ws["1"]["height"] == H - 36'; sleep 2
# ◀ ▶ (and ⌂ ☰) from the browser overlay go back to the terminal, same tmux window.
"${SSH[@]}" 'phonectl app open top >/dev/null; phonectl win list --json' > out/win-before.json
"${SSH[@]}" 'phonectl browser open about:blank' && geo 'b["visible"]' && navtap 1 \
  && geo 'not b["visible"] and ws["1"] is not None' && sleep 1 \
  && [ "$("${SSH[@]}" 'phonectl win list --json')" = "$(cat out/win-before.json)" ] \
  && pass "◀ with the browser visible: back to the terminal, same window" || fail "◀ leaves the browser overlay"
"${SSH[@]}" 'phonectl browser toggle' && geo 'b["visible"]' && navtap 3 && geo 'not b["visible"]' \
  && pass "⌂ with the browser visible: back to the terminal" || fail "⌂ leaves the browser overlay"
# the window's own close button (here: kill) must not leave an empty overlay on screen
"${SSH[@]}" 'phonectl browser toggle' && geo 'b["visible"]' \
  && "${SSH[@]}" 'SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock) swaymsg -q "[app_id=lpl-browser] kill"' \
  && geo 'b is None' && "${SSH[@]}" 'for i in $(seq 1 20); do SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock) swaymsg -t get_workspaces | python3 -c "import json,sys; sys.exit(not any(w[\"name\"]==\"1\" and w[\"focused\"] for w in json.load(sys.stdin)))" && exit 0; sleep 0.25; done; exit 1' \
  && pass "closing the browser window returns to the terminal" || fail "closing the browser leaves an empty overlay"
# A browser process without a window that goes away (the browser of an ended session,
# still exiting): the start must not wait for its window, but start a new one.
"${SSH[@]}" 'pkill firefox-esr; for i in $(seq 1 40); do pgrep -x firefox-esr >/dev/null || break; sleep 0.25; done
  cp /usr/bin/sleep /tmp/firefox-esr; (setsid /tmp/firefox-esr 3 >/dev/null 2>&1 &); sleep 0.3
  timeout 40 phonectl browser open about:blank' && geo 'b["visible"]' \
  && pass "browser starts although a leftover browser process is still exiting" || fail "browser start with a leftover process"
"${SSH[@]}" 'phonectl browser toggle'; geo 'not b["visible"]'
# A crashing browser must not bring up Mozilla's crash reporter window.
"${SSH[@]}" 'phonectl browser open about:blank && sleep 2 && pkill -SEGV -x firefox-esr; sleep 4
  ! pgrep -x firefox-esr >/dev/null && ! pgrep -x crashreporter >/dev/null' \
  && pass "browser crash: no crash reporter window" || fail "browser crash opens the crash reporter"
"${SSH[@]}" 'SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock) swaymsg -q workspace 1'
# After repeated crashes Firefox must still open, not ask for Troubleshoot Mode (lpl.js).
"${SSH[@]}" "echo 'user_pref(\"toolkit.startup.recent_crashes\", 9);' >> ~/.local/share/lpl/browser/prefs.js
  timeout 70 phonectl browser open about:blank" && geo 'b["visible"]' \
  && pass "browser opens after repeated crashes (no Troubleshoot Mode prompt)" || fail "browser after repeated crashes"
"${SSH[@]}" 'phonectl browser toggle'; geo 'not b["visible"]'
# ⊕ busy: bars.py shows it while the marker phonectl keeps during a browser start exists
# (set by hand here: in the VM the browser starts too fast to catch it on screen).
MARKER='/run/user/$(id -u)/lpl-browser-starting'
! orange 4 && "${SSH[@]}" "touch $MARKER" && sleep 0.5 && orange 4 \
  && "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/browser-busy.png \
  && "${SSH[@]}" "rm $MARKER" && sleep 0.5 && ! orange 4 \
  && pass "⊕ shows busy while the browser is starting" || fail "busy indicator on ⊕"
# Preload (browser_preload=yes): sets that marker while starting, ends hidden.
devconf 's/^browser_preload=.*/browser_preload=yes/'
"${SSH[@]}" "pkill firefox-esr; for i in \$(seq 1 40); do pgrep -x firefox-esr >/dev/null || break; sleep 0.25; done
  sleep 0.5; rm -f /run/user/\$(id -u)/lpl-browser-closed.*     # as in a new session
  (setsid phonectl browser preload >/dev/null 2>&1 &)
  for i in \$(seq 1 250); do [ -e $MARKER ] && exit 0; sleep 0.02; done; exit 1" \
  && pass "browser preload marks the browser as starting" || fail "browser preload"
geo 'b is not None and b["workspace"] == "web" and not b["visible"]' && sleep 1 && ! orange 4 \
  && "${SSH[@]}" "[ ! -e $MARKER ]" \
  && "${SSH[@]}" 'SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock) swaymsg -t get_tree | python3 -c "
import json,sys
def walk(n):
    yield n
    for c in n[\"nodes\"]+n[\"floating_nodes\"]: yield from walk(c)
sys.exit(not any(n.get(\"app_id\")==\"lpl-main\" and n[\"focused\"] for n in walk(json.load(sys.stdin))))"' \
  && pass "preloaded browser stays hidden; the terminal keeps the focus" || fail "preload: hidden, terminal focused"
navtap 4; geo 'b["visible"]' && pass "tap ⊕ shows the preloaded browser" || fail "tap ⊕ after preload"
# Closed stays closed: once its window is closed, no preload in this session until ⊕
CLOSED='/run/user/$(id -u)/lpl-browser-closed.*'
"${SSH[@]}" "SWAYSOCK=\$(ls /run/user/\$(id -u)/sway-ipc.*.sock) swaymsg -q '[app_id=lpl-browser] kill'
  for i in \$(seq 1 40); do ls $CLOSED >/dev/null 2>&1 && ! pgrep -x firefox-esr >/dev/null && break; sleep 0.25; done
  phonectl browser preload 2>&1 | grep -q 'not preloaded' && sleep 1 && ! pgrep -x firefox-esr >/dev/null" \
  && navtap 4 && geo 'b["visible"]' && "${SSH[@]}" "! ls $CLOSED 2>/dev/null && grep -q 'browser toggle: starting' ~/.cache/lpl-browser.log" \
  && pass "browser closed: no preload in this session; ⊕ opens it (start logged)" || fail "browser closed stays closed"
"${SSH[@]}" 'phonectl browser toggle'; devconf 's/^browser_preload=.*/browser_preload=no/'

# Keyboard focus: whenever the terminal is shown, it has it.
SWAY='export SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock);'
NEWTERM='swaymsg -q exec "foot -a lpl-main tmux new-session -A -s main"'
# focused: the focused sway window is the main terminal, on workspace 1 (waits up to 5 s)
focused() { "${SSH[@]}" "python3 - 'any(n.get(\"app_id\") == \"lpl-main\" and n[\"focused\"] for n in walk(ws[\"1\"]))'" < tests/focus.py; }
# typed WORD: keys from the VM's keyboard arrive in the main terminal
typed() { python3 tests/qmp.py type "echo $1"$'\n' && sleep 0.5 && "${SSH[@]}" "phonectl screen | grep -qx $1"; }
"${SSH[@]}" 'phonectl kbd hide; phonectl browser window' && ! focused 2>/dev/null && navtap 6 && focused \
  && "${SSH[@]}" 'phonectl browser window' && navtap 1 && focused && typed focusnav \
  && pass "focus: ◀ ▶ take the keyboard from a tiled browser to the terminal" || fail "focus after ◀ ▶"
"${SSH[@]}" 'phonectl browser toggle; phonectl browser toggle' && geo 'b["visible"]' && navtap 6 && focused && typed focusoverlay \
  && pass "focus: ▶ from the browser overlay: terminal focused" || fail "focus after leaving the overlay"
"${SSH[@]}" 'phonectl kbd show' && focused && navtap 5 && sleep 0.5 && focused && "${SSH[@]}" 'phonectl kbd toggle' && focused \
  && "${SSH[@]}" 'phonectl kbd hide' && focused && typed focuskbd \
  && pass "focus: kept across showing / hiding the keyboard and taps on ⌨" || fail "focus after the keyboard"
"${SSH[@]}" "$SWAY tmux kill-server; sleep 1; $NEWTERM" && focused && sleep 1 && typed focusnew \
  && pass "focus: a new main terminal (swaymsg exec) has the keyboard" || fail "focus: new terminal"
"${SSH[@]}" "$SWAY phonectl browser toggle && tmux kill-server && sleep 1 && swaymsg -q workspace web && $NEWTERM" \
  && focused && sleep 1 && typed focusweb \
  && pass "focus: a terminal started over the browser overlay: workspace 1, focused" || fail "focus: new terminal over the overlay"

# A terminal that is gone (all shells exited) comes back with ⌂, ☰ and `app open`.
running() { "${SSH[@]}" 'for i in $(seq 1 20); do tmux has-session -t main 2>/dev/null && exit 0; sleep 0.25; done; exit 1'; }
"${SSH[@]}" 'tmux kill-server; pkill -f "^foot -a lpl-main"; for i in $(seq 1 20); do pgrep -f "^foot -a lpl-main" >/dev/null || break; sleep 0.25; done
  ! pgrep -f "^foot -a lpl-main" >/dev/null && ! tmux has-session -t main 2>/dev/null && phonectl app open shell' \
  && running && focused && sleep 1 && typed backhome \
  && [ "$("${SSH[@]}" 'phonectl win list --json' | python3 -c 'import json,sys; print([w["name"] for w in json.load(sys.stdin)])')" = "['shell']" ] \
  && pass "terminal gone: app open shell (⌂) starts it again, focused, one window" || fail "restart the terminal (app open shell)"
python3 tests/qmp.py type $'exit\n'; sleep 1
! "${SSH[@]}" 'tmux has-session -t main 2>/dev/null' && navtap 3 && running && focused && sleep 1 && typed backnav \
  && pass "exit in the last shell, then a tap on ⌂: terminal back, focused" || fail "⌂ after exit"

# Launcher (☰): a popup with a box per app; ☰ again closes it, one tap on a box opens.
popup() { "${SSH[@]}" "for i in \$(seq 1 20); do pgrep -f 'phonectl app pick\$' >/dev/null; [ \$? = $1 ] && exit 0; sleep 0.25; done; exit 1"; }   # popup 0: open, 1: closed
"${SSH[@]}" 'phonectl browser toggle' && geo 'b["visible"]' && navtap 2 && popup 0 && focused \
  && pass "☰ over the browser overlay: terminal shown, launcher open" || fail "☰ opens the launcher"
sleep 0.5; "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/launcher.png
"${SSH[@]}" '[ "$(tmux list-clients -t main -F "#{client_utf8}")" = 1 ]' \
  && pass "main terminal: tmux shows UTF-8 (app glyphs)" || fail "main terminal: tmux without UTF-8"
navtap 2 && popup 1 && pass "☰ again closes the launcher" || fail "☰ toggles the launcher"
# the first row's second box (apps in file order: browser, edit, ...), in the popup's top
"${SSH[@]}" 'phonectl app list | sed -n 2p | grep -q " edit "' && navtap 2 && popup 0 && sleep 0.5 \
  && python3 tests/qmp.py tap 0.75 "$(awk "BEGIN{print 126/$H}")" && popup 1 && sleep 0.5 \
  && "${SSH[@]}" 'phonectl win list | grep -qx "\* [0-9] edit"' && focused \
  && pass "launcher: one tap on a box opens the app and closes the popup" || fail "launcher: tap opens an app"
# the browser's box (first) opens it as ⊕ does: the overlay, full height; so does
# `app open browser` when it is a tiled window
"${SSH[@]}" 'phonectl app list | sed -n 1p | grep -q " browser "' && geo 'b is not None and not b["visible"]' && navtap 2 && popup 0 && sleep 0.5 \
  && python3 tests/qmp.py tap 0.25 "$(awk "BEGIN{print 126/$H}")" && popup 1 \
  && geo 'b["workspace"] == "web" and b["visible"] and b["height"] == H - 36' \
  && pass "launcher: the browser opens as the full overlay" || fail "launcher: browser entry"
"${SSH[@]}" 'phonectl browser window' && geo 'b["workspace"] == "1"' && "${SSH[@]}" 'phonectl app open browser' \
  && geo 'b["workspace"] == "web" and b["visible"] and b["height"] == H - 36' \
  && pass "app open browser: a tiled browser becomes the overlay again" || fail "app open browser from window mode"
"${SSH[@]}" 'phonectl browser toggle'; geo 'not b["visible"]'
"${SSH[@]}" 'tmux kill-window -t main:edit; tmux kill-server; sleep 1; phonectl app menu >/dev/null 2>&1 & ' ; popup 0 && running && focused \
  && pass "terminal gone: app menu (☰) starts it and opens the launcher" || fail "☰ without a terminal"
python3 tests/qmp.py type q; popup 1 || fail "launcher: q closes it"

# instances: shell is "multi" (each open a new window), top "single" (its window again);
# ⌂ (app open shell --focus) goes to the first shell window and opens none.
WINS="tmux list-windows -t main -F '#{window_index}:#{window_name}' | xargs"
BEFORE=$("${SSH[@]}" "$WINS")
AFTER=$("${SSH[@]}" "phonectl app open shell; phonectl app open shell; phonectl app open top; phonectl app open top; $WINS")
HOME_W=$("${SSH[@]}" "phonectl app open shell --focus; $WINS; tmux display -p -t main '#{window_index}'")
count() { tr ' ' '\n' <<<"$1" | grep -c ":$2\$"; }
[ "$(count "$AFTER" shell)" = $(($(count "$BEFORE" shell) + 2)) ] && [ "$(count "$AFTER" top)" = 1 ] \
  && [ "$(head -1 <<<"$HOME_W")" = "$AFTER" ] \
  && [ "$(tail -1 <<<"$HOME_W")" = "$(tr ' ' '\n' <<<"$AFTER" | grep -m1 ':shell$' | cut -d: -f1)" ] \
  && pass "app instances: Shell twice = two new windows, top twice = one; ⌂ = the first shell" \
  || fail "app instances (before: $BEFORE; after: $AFTER; ⌂: $HOME_W)"
for w in $AFTER; do grep -qw "$w" <<<"$BEFORE" || "${SSH[@]}" "tmux kill-window -t main:${w%%:*}"; done

# On-screen keyboard: Ctr and + are on the same layer, so Ctrl + "+" reaches the terminal
# (foot: bigger font). Real taps: Ctr = 2nd of 10 keys in row 1, + (⇧ then =) in row 2.
"${SSH[@]}" 'phonectl app open shell && phonectl kbd show' && geo 'ws["1"]["height"] == H - 316' && sleep 1
# kbdtap X ROW: X = fraction of the width, ROW 1-6 of the 280 px keyboard above the nav bar
kbdtap() { python3 tests/qmp.py tap "$1" "$(awk "BEGIN{print ($H-316+($2-0.5)*280/6)/$H}")"; sleep 0.4; }
"${SSH[@]}" 'sleep 0.5; phonectl screenshot -' > out/screenshots/kbd.png
# cols: width of the main terminal in cells
cols() { "${SSH[@]}" 'sleep 1; tmux display -p -t main "#{client_width}"'; }
C=$(cols); kbdtap 0.5 3; kbdtap 0.15 1; kbdtap 0.08 5; kbdtap 0.958 2; kbdtap 0.15 1
[ "$(cols)" -lt "$C" ] && focused && pass "keyboard: Ctr + ⇧ + = (Ctrl +) reaches the terminal (foot zooms in)" || fail "keyboard: Ctrl + '+'"
# Plain ! and ? are ⇧ 1 and ⇧ . (wvkbd 0.15's "latin" keymap, both of our layers; the ¡ ¿
# key on the second is another key). ⇧ = row 5 first, 1 = row 2 first of 12, . = row 6 at 8/10.
"${SSH[@]}" 'tmux send-keys -t main C-u'; kbdtap 0.08 5; kbdtap 0.042 2; kbdtap 0.08 5; kbdtap 0.8 6; sleep 0.5
"${SSH[@]}" 'tmux capture-pane -p -t main' | grep -q '!?[[:space:]]*$' \
  && pass "keyboard: ⇧ 1 and ⇧ . type a plain ! and ?" || fail "keyboard: ⇧ 1 / ⇧ . don't type ! ?"
"${SSH[@]}" 'tmux send-keys -t main C-u'
"${SSH[@]}" 'phonectl kbd hide; pkill -f "^foot -a lpl-main"; sleep 0.5; phonectl app open shell'

# Sound card workaround of the OnePlus 6 (adsp-link.sh), with a fake driver folder and
# qrtr-lookup: nothing to do while the DSP's service is there; else it writes the channel
# to "unbind" until the service shows up.
"${SSH[@]}" 'set -e; d=$(mktemp -d); mkdir $d/drv $d/bin; c=remoteproc-adsp:glink-edge.IPCRTR.-1.-1
  : > $d/drv/$c; : > $d/drv/unbind; : > $d/drv/bind; cat > $d/script
  printf "#!/bin/sh\n[ -e $d/up ] || grep -q . $d/drv/unbind && echo \" 769 1 0 5 11 SLIMbus\"\n" > $d/bin/qrtr-lookup
  chmod +x $d/bin/qrtr-lookup
  run() { PATH=$d/bin:$PATH LPL_QRTR_DRIVER=$d/drv LPL_ADSP_WAIT=1 sh $d/script; }
  : > $d/up; out=$(run); [ -z "$out" ] && [ ! -s $d/drv/unbind ] || exit 1
  rm $d/up; out=$(run); [ "$(cat $d/drv/unbind)" = $c ] && echo "$out" | grep -q "back after try 1" || exit 1
  rm $d/drv/$c; : > $d/drv/unbind; out=$(run); echo "$out" | grep -q "nothing to reconnect" && [ ! -s $d/drv/unbind ] || exit 1
  rm -r $d' < image/devices/oneplus-enchilada/overlay/usr/share/lpl/adsp-link.sh \
  && pass "sound card workaround (adsp-link.sh): idle with the DSP service there, reconnects without it" \
  || fail "sound card workaround (adsp-link.sh)"

# Debug snapshot: as root over SSH to the laptop (the manual's one-liner), and as phone.
KBDPID=$("${SSH[@]}" 'pgrep -x wvkbd-mobintl')
"${ROOT[@]}" 'phonectl debug snapshot -' > out/debug-snapshot.tar.gz 2> out/debug-snapshot.log \
  && python3 -I - out/debug-snapshot.tar.gz <<'EOF' \
  && pass "debug snapshot as root: session state, screenshot, logs, journal" || fail "debug snapshot as root (out/debug-snapshot.log)"
import json, sys, tarfile
t = tarfile.open(sys.argv[1])
f = {m.name.split("/", 1)[1]: t.extractfile(m).read() for m in t}
notes = f["snapshot.txt"].decode()
assert [x for x in notes.split("\n") if ": " in x and not x.endswith(": ok")] == [], notes
assert json.loads(f["status.json"])["keyboard_running"]
assert any(i["type"] == "keyboard" for i in json.loads(f["sway-inputs.json"]))
assert b"lpl-main" in f["sway-tree.json"] and json.loads(f["sway-seats.json"])
assert f["screenshot.png"].startswith(b"\x89PNG")
assert b"wvkbd-mobintl -H" in f["keyboard.txt"] and b"phonectl watch" in f["watch.txt"]
assert b"in_mode=0" in f["tmux.txt"] and b"ixon" in f["tmux.txt"]
assert all(k in f["tmux.txt"] for k in (b"key_table=root", b"input_off=0", b"synchronized=0",
                                         b"synchronize-panes=0", b"WCHAN", b"State:"))
assert b"bash" in f["kernel-stacks.txt"]
assert b"starting wvkbd-mobintl" in f["logs.txt"]
assert len(f["journal.txt"].splitlines()) > 5 and b"poll" in f["kernel-stacks.txt"]
EOF
"${SSH[@]}" 'rm -f ~/smoke-debug.tar.gz; phonectl debug snapshot ~/smoke-debug.tar.gz >/dev/null 2>&1
  [ "$(stat -c %a ~/smoke-debug.tar.gz)" = 600 ] && tar -xzOf ~/smoke-debug.tar.gz --wildcards "*/journal.txt" | grep -qx "not collected: needs root"
  r=$?; rm -f ~/smoke-debug.tar.gz; exit $r' && [ "$("${SSH[@]}" 'pgrep -x wvkbd-mobintl')" = "$KBDPID" ] \
  && pass "debug snapshot as phone: mode 0600, no journal; keyboard untouched" || fail "debug snapshot as phone"

# Font size: default 9, kept in the user layer, the terminal restarts with it.
C9=$(cols)
"${SSH[@]}" '[ "$(phonectl font get)" = 9 ] && [ "$(phonectl font set 12)" = 12 ] && grep -qx size=12 ~/.config/lpl/font.conf && ! phonectl font set 99 2>/dev/null' \
  && focused && [ "$(cols)" -lt "$C9" ] && "${SSH[@]}" 'pgrep -f "^foot -a lpl-main --config=/run/user/[0-9]*/lpl-foot.ini " >/dev/null && [ "$(pgrep -fc "^foot -a lpl-main")" = 1 ]' \
  && sleep 1 && typed fontbig \
  && "${SSH[@]}" 'grep -qx font=monospace:size=12 /run/user/$(id -u)/lpl-foot.ini' \
  && pass "phonectl font set 12: saved, terminal restarted bigger, same session, focused" || fail "phonectl font set"
"${SSH[@]}" 'phonectl font smaller >/dev/null && [ "$(phonectl font bigger)" = 12 ] && phonectl font get --json' \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(not (d["size"] == 12 and d["set"]))' \
  && pass "phonectl font smaller / bigger / get --json" || fail "phonectl font smaller / bigger"
# A user's own foot.ini goes on top of the system file, which stays in force (here: made
# visible by a wide padding there).
"${ROOT[@]}" 'sed -i s/^pad=4x4$/pad=60x4/ /etc/xdg/foot/foot.ini'
"${SSH[@]}" 'mkdir -p ~/.config/foot && printf "[main]\nfont=monospace:size=14\n" > ~/.config/foot/foot.ini && phonectl font set 9 >/dev/null' \
  && P=$(cols) && [ "$P" -lt "$C9" ] && "${SSH[@]}" 'rm ~/.config/lpl/font.conf && [ "$(phonectl font get)" = 14 ] && pkill -f "^foot -a lpl-main" && sleep 0.5 && phonectl app open shell' \
  && [ "$(cols)" -lt "$P" ] \
  && pass "a user foot.ini applies on top of the system defaults (padding kept)" || fail "foot: system defaults with a user foot.ini"
"${ROOT[@]}" 'sed -i s/^pad=60x4$/pad=4x4/ /etc/xdg/foot/foot.ini && sync'
"${SSH[@]}" 'rm -r ~/.config/foot; phonectl font set 9 >/dev/null; rm ~/.config/lpl/font.conf'
# UTF-8 for the whole session: its environment, and a tmux that isn't told (-u) sees it.
"${SSH[@]}" "$SWAY"' tr "\0" "\n" < /proc/$(pgrep -ox sway)/environ | grep -qx LANG=C.UTF-8 || exit 1
  swaymsg -q exec "foot -a lpl-utf8 tmux -L utf8 new-session"; r=1
  for i in $(seq 20); do [ "$(tmux -L utf8 list-clients -F "#{client_utf8}" 2>/dev/null)" = 1 ] && { r=0; break; }; sleep 0.25; done
  tmux -L utf8 kill-server; exit $r' \
  && pass "session locale C.UTF-8: any terminal's tmux shows UTF-8" || fail "session locale (session.sh)"

# Sound (ADR 0026): PipeWire + WirePlumber + pipewire-pulse as the phone user's services,
# on the VM's sound card (an HDA codec to a silent backend, run-vm.sh). Not for root.
"${SSH[@]}" 'for i in $(seq 1 30); do systemctl --user is-active -q pipewire wireplumber pipewire-pulse && wpctl status 2>/dev/null | grep -q "Built-in Audio" && exit 0; sleep 1; done; exit 1' \
  && "${SSH[@]}" '[ -S "$XDG_RUNTIME_DIR/pulse/native" ] && systemctl --user is-enabled -q pipewire.socket pipewire-pulse.socket' \
  && "${ROOT[@]}" '! pgrep -u root -x "pipewire|wireplumber|pipewire-pulse" >/dev/null' \
  && pass "sound: PipeWire, WirePlumber, pipewire-pulse run as phone (not root), the card found" || fail "sound services (journalctl --user -u pipewire -u wireplumber in VM)"
"${SSH[@]}" '[ -z "$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>&1 >/dev/null)" ]' \
  && pass "sound: command-line clients print no RTKit warnings (client.conf.d)" || fail "sound: wpctl warnings (/etc/pipewire/client.conf.d/50-lpl.conf)"
"${SSH[@]}" 'phonectl volume set 60 >/dev/null && [ "$(phonectl volume)" = 60 ] && [ "$(phonectl volume set 30)" = 30 ] && [ "$(phonectl volume +25)" = 55 ] \
  && [ "$(phonectl volume -80)" = 0 ] && [ "$(phonectl volume set 250)" = 100 ] && [ "$(phonectl volume +5)" = 100 ] && [ "$(phonectl volume set 45)" = 45 ] \
  && [ "$(wpctl get-volume @DEFAULT_AUDIO_SINK@)" = "Volume: 0.45" ] && [ "$(phonectl volume mute)" = "45 muted" ] \
  && wpctl get-volume @DEFAULT_AUDIO_SINK@ | grep -q MUTED && [ "$(phonectl volume unmute)" = 45 ] \
  && phonectl volume mute >/dev/null && [ "$(phonectl volume +10)" = 55 ] && ! phonectl volume set abc 2>/dev/null' \
  && "${SSH[@]}" 'phonectl volume --json' | json 'd["available"] and d["percent"] == 55 and not d["muted"] and d["mutable"] and d["sink"].startswith("alsa_output.") and d["output"]' \
  && pass "volume get / set / +N / -N / mute / unmute through PipeWire; a new level unmutes" || fail "volume verb (wpctl)"
# A card that offers only its "Voice Call" profile (OnePlus 6, ADR 0026 note 2026-12-08):
# reported, against stand-ins for wpctl / pw-dump; not with another profile, nor here.
PWFAKE=/tmp/lpl-fake-pw
VOICE='{"name": "off", "available": "yes"}, {"name": "Voice Call", "available": "yes"}, {"name": "pro-audio", "available": "unknown"}'
pwfake() { "${SSH[@]}" "export PATH=$PWFAKE:\$PATH PROFILES='$1'; $2"; }
"${SSH[@]}" "rm -rf $PWFAKE; mkdir -p $PWFAKE && cat > $PWFAKE/fake-pw.sh && chmod +x $PWFAKE/fake-pw.sh
  ln -s fake-pw.sh $PWFAKE/wpctl && ln -s fake-pw.sh $PWFAKE/pw-dump" < tests/fake-pw.sh \
  && pwfake "$VOICE" 'phonectl volume --json' | json 'd["available"] and d["voice_call_only"] is True and d["output"] == "Built-in Audio Earpiece"' \
  && pwfake "$VOICE" '[ "$(phonectl volume 2>/dev/null)" = 40 ] && phonectl volume 2>&1 >/dev/null | grep -q "only the earpiece"' \
  && pwfake "$VOICE, {\"name\": \"HiFi\", \"available\": \"yes\"}" 'phonectl volume --json' | json 'd["voice_call_only"] is False' \
  && "${SSH[@]}" 'phonectl volume --json' | json 'd["voice_call_only"] is False' \
  && pass "volume: only a Voice Call profile (earpiece) is reported (voice_call_only)" || fail "volume: voice_call_only (fake wpctl / pw-dump)"
"${SSH[@]}" "rm -rf $PWFAKE"
# The card gone (6.18's missing sound card), then back late: PipeWire takes it when it
# comes, the volume as it was. Unbound by its driver: PipeWire holds the module.
CARD=$("${ROOT[@]}" 'basename "$(readlink -f /sys/class/sound/card0/device)"')
"${ROOT[@]}" "echo $CARD > /sys/bus/pci/drivers/snd_hda_intel/unbind" \
  && "${SSH[@]}" 'for i in $(seq 1 20); do phonectl volume --json | python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not (d[\"available\"] is False and d[\"reason\"] == \"no sound card\"))" && exit 0; sleep 0.5; done; exit 1' \
  && "${SSH[@]}" '! phonectl volume set 50 2>/dev/null && [ "$(phonectl volume)" = "not available (no sound card)" ]' \
  && "${ROOT[@]}" "echo $CARD > /sys/bus/pci/drivers/snd_hda_intel/bind" \
  && "${SSH[@]}" 'for i in $(seq 1 20); do [ "$(phonectl volume 2>/dev/null)" = 55 ] && exit 0; sleep 0.5; done; exit 1' \
  && pass "no sound card: volume not available, set refused; the card back late: found, volume kept" || fail "sound card gone / back"
# Play and record, in RAM: the card's playback, then its capture device runs; both are
# closed again a few seconds after (WirePlumber suspends idle devices: no wakeups).
"${SSH[@]}" 'cd "$XDG_RUNTIME_DIR" && python3 -c "
import math, struct, wave
w = wave.open(\"lpl-tone.wav\", \"wb\"); w.setnchannels(1); w.setsampwidth(2); w.setframerate(48000)
w.writeframes(b\"\".join(struct.pack(\"<h\", int(8000 * math.sin(i / 17))) for i in range(48000 * 2)))"
  pw-play lpl-tone.wav & sleep 1; grep -q RUNNING /proc/asound/card0/pcm0p/sub0/status || exit 1; wait
  timeout -s INT 2 pw-record lpl-rec.wav; [ $(stat -c %s lpl-rec.wav) -gt 100000 ] || exit 1
  rm -f lpl-tone.wav lpl-rec.wav
  for i in $(seq 1 30); do ! grep -qv closed /proc/asound/card*/pcm*/sub*/status && exit 0; sleep 0.5; done; exit 1' \
  && pass "sound: pw-play plays, pw-record records (to RAM); idle devices closed after" || fail "sound: play / record / idle suspend"
# The mic-in-use dot (bars.py): orange in the status bar while recording, gone after.
micdot() { "${SSH[@]}" "export XDG_RUNTIME_DIR=/run/user/\$(id -u); export WAYLAND_DISPLAY=\$(ls \$XDG_RUNTIME_DIR | grep -m1 '^wayland-[0-9]*$')
  grim -t ppm -g '0,0 432x32' - | python3 -c 'import sys; d=sys.stdin.buffer.read().split(b\"\\n\",3)[3]; sys.exit(not sum(d[i]>180 and 60<d[i+1]<180 and d[i+2]<60 for i in range(0,len(d),3))>20)'"; }
devconf 's/^notch_height=.*/notch_height=32/' && "${SSH[@]}" 'phonectl bar restart'; geo 'ws["1"]["y"] == 32'; sleep 2
! micdot && "${SSH[@]}" '(timeout -s INT 6 pw-record "$XDG_RUNTIME_DIR/lpl-rec.wav" >/dev/null 2>&1 &)' && sleep 3 && micdot \
  && "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/mic-dot.png \
  && "${SSH[@]}" 'sleep 3; rm -f "$XDG_RUNTIME_DIR/lpl-rec.wav"; for i in $(seq 1 30); do ! grep -qv closed /proc/asound/card*/pcm*c/sub*/status && exit 0; sleep 0.5; done; exit 1' \
  && sleep 2.5 && ! micdot \
  && pass "status bar: mic-in-use dot while recording, gone after (out/screenshots/mic-dot.png)" || fail "mic-in-use dot (bars.py)"
devconf 's/^notch_height=.*/notch_height=0/' && "${SSH[@]}" 'phonectl bar restart'; geo 'ws["1"]["height"] == H - 36'
# The browser plays through PipeWire (its PulseAudio socket): the sound test page, a tap
# on its first button (sound only after a tap).
ffstream() { "${SSH[@]}" 'for i in $(seq 1 20); do pw-dump 2>/dev/null | python3 -c "
import json, sys
sys.exit(not any(o.get(\"type\", \"\").endswith(\"Node\") and (o.get(\"info\") or {}).get(\"props\", {}).get(\"media.class\") == \"Stream/Output/Audio\"
                 and \"Firefox\" in (o[\"info\"][\"props\"].get(\"application.name\") or \"\") for o in json.load(sys.stdin)))" && exit 0; sleep 0.25; done; exit 1'; }
# (Wait for the page's title; a second tap if the first only focused the window.)
"${SSH[@]}" 'timeout 70 phonectl browser open file:///usr/share/lpl/sound-test.html' && geo 'b["visible"]' \
  && "${SSH[@]}" "$SWAY"' for i in $(seq 1 60); do swaymsg -t get_tree | grep -q "\"name\": \"Sound test" && exit 0; sleep 0.25; done; exit 1' \
  && sleep 1 && python3 tests/qmp.py tap 0.5 0.2 && { ffstream || { python3 tests/qmp.py tap 0.5 0.2 && ffstream; }; } \
  && pass "browser: the sound test page plays through PipeWire (Firefox stream)" \
  || { fail "browser sound (sound-test.html, out/screenshots/browser-sound.png)"; "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/browser-sound.png; }
# back to a blank page (later checks look at pixels where the page's black video was)
"${SSH[@]}" 'timeout 30 phonectl browser open about:blank >/dev/null; phonectl browser toggle'; geo 'not b["visible"]'

# Quick settings (docs/specs/quick-settings.md). The VM has no backlight or
# Bluetooth: the verbs first report that, then run against stand-ins (tests/fake-hw.py).
FAKE=/tmp/lpl-fake
"${SSH[@]}" "rm -rf $FAKE; mkdir -p $FAKE/bin $FAKE/state/backlight/test && cat > $FAKE/fake-hw.py && chmod +x $FAKE/fake-hw.py
  for t in busctl sudo; do ln -sf ../fake-hw.py $FAKE/bin/\$t; done" < tests/fake-hw.py
fake() { "${SSH[@]}" "export PATH=$FAKE/bin:\$PATH LPL_SYS_BACKLIGHT=$FAKE/state/backlight LPL_RFKILL_DEV=$FAKE/state/rfkill-dev; $1"; }
# json EXPRESSION: true for the JSON object on stdin (as d)
"${SSH[@]}" 'phonectl brightness --json' | json 'd["available"] is False' \
  && "${SSH[@]}" '[ "$(phonectl brightness)" = "not available (no backlight)" ] && ! phonectl brightness set 50 2>/dev/null' \
  && pass "brightness without a backlight: available=false, set refused" || fail "brightness without a backlight"
fake "cd $FAKE/state/backlight/test && echo 1023 > max_brightness && echo 512 > brightness
  [ \"\$(phonectl brightness)\" = 50 ] && [ \"\$(phonectl brightness set 80)\" = 80 ] && [ \$(cat brightness) = 818 ] \
  && [ \"\$(phonectl brightness -15)\" = 65 ] && [ \"\$(phonectl brightness +5)\" = 70 ] && [ \"\$(phonectl brightness set 0)\" = 5 ] && [ \$(cat brightness) = 51 ] \
  && [ \"\$(phonectl brightness -50)\" = 5 ] && [ \"\$(phonectl brightness set 250)\" = 100 ] && [ \$(cat brightness) = 1023 ] \
  && ! phonectl brightness set abc 2>/dev/null" \
  && fake 'phonectl brightness set 40 --json' | json 'd["available"] and d["percent"] == 40 and d["raw"] == 409 and d["min"] == 5' \
  && pass "brightness get / set / +N / -N / --json: percent, never below the minimum" || fail "brightness verb"


"${SSH[@]}" 'phonectl bt status --json' | json 'd["available"] is False' && "${SSH[@]}" '! phonectl bt on 2>/dev/null' \
  && pass "bt without Bluetooth: available=false, on refused" || fail "bt without Bluetooth"
# the events written for the radio switch: idx 0, type 2 (bluetooth), CHANGE_ALL, soft
fake "R=$FAKE/state/rfkill-dev; : > \$R; phonectl bt off >/dev/null && [ \"\$(od -An -tx1 \$R | tr -d ' \n')\" = 0000000002030100 ] \
  && [ \"\$(phonectl bt status)\" = 'hci0: off' ] && : > \$R && phonectl bt on >/dev/null && [ \"\$(od -An -tx1 \$R | tr -d ' \n')\" = 0000000002030000 ]" \
  && fake 'phonectl bt status --json' | json 'd["available"] and d["powered"] and d["connected"] == ["Test headset"]' \
  && pass "bt off / on / status --json (stand-in BlueZ; rfkill events)" || fail "bt verb"

fake "cd $FAKE/state; : > sudo.log; phonectl suspend && phonectl power restart && phonectl power off && ! phonectl power off now 2>/dev/null && ! phonectl suspend now 2>/dev/null \
  && [ \"\$(cat sudo.log)\" = \"\$(printf -- '-n /usr/bin/systemctl %s\n' suspend reboot poweroff)\" ] \
  && : > sudo-fail && ! phonectl power restart 2>/dev/null && makoctl list | grep -q \"Can't restart\"; r=\$?; rm -f sudo-fail; phonectl notify dismiss --all; exit \$r" \
  && pass "suspend / power restart / power off: the allowed commands; a refusal is notified" || fail "power verbs"
# Suspend when locked (ADR 0018): a made-up battery and USB port, the stand-in sudo for
# the suspend, a 2 s delay. nsusp: how many suspends were asked for. dark: lock + screen off.
devconf 's/^suspend_delay=.*/suspend_delay=2/'
# LPL_SUSPEND_STATS doesn't exist here: these never-answered requests aren't judged.
PS="export LPL_POWER_SUPPLY=/tmp/lpl-ps LPL_SUSPEND_STATS=/tmp/lpl-ss LPL_RESUMED=/tmp/lpl-resumed; F=/tmp/lpl-ps; nsusp() { grep -c 'systemctl suspend' $FAKE/state/sudo.log; }
  supply() { echo \$1 > \$F/bat/status; echo \$2 > \$F/usb/online; }; dark() { phonectl power blank >/dev/null; }
  waiting() { sleep 0.6; phonectl power status --json | python3 -c 'import json,sys; sys.exit(not json.load(sys.stdin)[\"autosuspend_waiting\"])'; }"
fake "$PS; mkdir -p \$F/bat \$F/usb && echo Battery > \$F/bat/type && echo USB > \$F/usb/type && supply Discharging 0
  : > $FAKE/state/sudo.log; dark && sleep 1 && [ \$(nsusp) = 0 ] && waiting && sleep 3 && [ \$(nsusp) = 1 ] && sleep 3 && [ \$(nsusp) = 1 ] \
  && phonectl power status --json | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(not (d[\"on_battery\"] and d[\"suspend_delay\"] == 2 and d[\"locked\"]))' \
  && phonectl power wake && ! waiting" \
  && pass "suspend when locked: dark + locked on battery, after the delay (once); screen on ends it" || fail "suspend when locked (battery)"
fake "$PS; : > $FAKE/state/sudo.log; supply Charging 1; dark && sleep 4 && [ \$(nsusp) = 0 ] && waiting \
  && supply Discharging 0 && sleep 1 && [ \$(nsusp) = 0 ] && sleep 3 && [ \$(nsusp) = 1 ]; r=\$?; phonectl power wake; exit \$r" \
  && pass "suspend when locked: on USB power it stays awake; unplugged, it suspends after the delay" || fail "suspend when locked (USB power)"
# A full battery still says "Full" after an unplug (OnePlus 6, 2026-12-05): USB offline decides
# (the waiter before, which asked the stand-in for a suspend that never came, must be gone
# first: it would hold the lock and not ask again for RESUME_WAIT)
fake "$PS; : > $FAKE/state/sudo.log; supply Full 1; sleep 1; ! waiting && dark && sleep 4 && [ \$(nsusp) = 0 ] && waiting \
  && supply Full 0 && sleep 1 && [ \$(nsusp) = 0 ] && sleep 3 && [ \$(nsusp) = 1 ]; r=\$?; phonectl power wake; supply Discharging 0; exit \$r" \
  && pass "suspend when locked: a battery still \"Full\" after an unplug counts as battery (USB offline)" || fail "suspend when locked (Full, unplugged)"
fake "$PS; : > $FAKE/state/sudo.log; dark && sleep 1 && phonectl power wake && sleep 4 && [ \$(nsusp) = 0 ] && ! waiting" \
  && pass "suspend when locked: the screen on again within the delay: no suspend" || fail "suspend when locked (screen on again)"
# After a resume (sleep-hook.sh runs `power resumed`): woken by the Power key's IRQ
# (/sys/power/pm_wakeup_irq, a made-up /sys) the screen comes on and Power's release right
# after doesn't switch it off; woken by another IRQ, or none, it stays dark and counts.
IRQ="I=/tmp/lpl-irq; mkdir -p \$I/power \$I/kernel/irq/180 \$I/kernel/irq/77
  echo pm8941_pwrkey > \$I/kernel/irq/180/actions; echo pmi8998-charger > \$I/kernel/irq/77/actions
  resumed() { rm -f \$I/power/pm_wakeup_irq; [ -z \"\$1\" ] || echo \$1 > \$I/power/pm_wakeup_irq; LPL_SYS_IRQ=\$I phonectl power resumed; }
  screen() { phonectl power status --json | python3 -c \"import json,sys; sys.exit(json.load(sys.stdin)['screen'] != '\$1')\"; }"
fake "$PS; $IRQ; : > $FAKE/state/sudo.log; dark && resumed 77 && screen off && waiting && resumed '' && screen off && waiting \
  && resumed 180 && screen on && ! waiting" \
  && "${SSH[@]}" "cut -d' ' -f1 /proc/uptime > /tmp/lpl-resumed" \
  && fake "$PS; $IRQ; phonectl power button && screen on && sleep 2.5 && phonectl power button && screen off; r=\$?; phonectl power wake; rm -rf \$I; exit \$r" \
  && pass "after a resume: woken by Power, screen on (its release doesn't blank); by anything else, dark" || fail "power resumed (wake source)"
"${SSH[@]}" 'rm -f /tmp/lpl-resumed'
fake "$PS; : > $FAKE/state/sudo.log; (phonectl power inhibit --why smoke-job -- sleep 7 >/dev/null 2>&1 &); sleep 0.5
  phonectl power status --json | python3 -c 'import json,sys; i=json.load(sys.stdin)[\"inhibitors\"]; sys.exit(not (len(i) == 1 and i[0][\"why\"] == \"smoke-job\" and i[0][\"command\"] == \"sleep 7\"))' \
  && phonectl power status | grep -q '^inhibited by: smoke-job' && dark && sleep 4 && [ \$(nsusp) = 0 ] \
  && phonectl suspend && [ \$(nsusp) = 1 ] && sleep 6 && [ \$(nsusp) = 2 ] && [ -z \"\$(ls \$XDG_RUNTIME_DIR/lpl-inhibit)\" ]; r=\$?; phonectl power wake; exit \$r" \
  && pass "power inhibit: no suspend by itself while the command runs (phonectl suspend still does); after it, the delay" || fail "power inhibit"
fake "$PS; phonectl power inhibit -- sh -c 'phonectl power status --json | grep -q \"\\\"why\\\": \\\"sh\\\"\" && exit 3'; [ \$? = 3 ] \
  && [ -z \"\$(phonectl power status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)[\"inhibitors\"] or \"\")')\" ] \
  && ! phonectl power inhibit sleep 1 2>/dev/null && ! phonectl power inhibit -- /nonexistent 2>/dev/null" \
  && pass "power inhibit: exit status passed on, gone after the command, usage checked" || fail "power inhibit (exit status)"
# A failing automatic suspend (the stand-in answers like the OnePlus 6 with its USB stuck,
# 2026-12-07): nothing after one; after two the notification and suspend_failing; still one
# notification and one request per delay after more; a good suspend clears both.
SS="SS=/tmp/lpl-ss; rm -rf \$SS \$XDG_RUNTIME_DIR/lpl-suspend.json ~/.cache/lpl-autosuspend.log; mkdir -p \$SS
  for n in success fail failed_freeze failed_prepare failed_suspend failed_suspend_late failed_suspend_noirq; do echo 0 > \$SS/\$n; done
  asks() { for i in \$(seq 60); do [ \$(nsusp) -ge \$1 ] && { sleep 0.7; return; }; sleep 0.25; done; return 1; }
  notices() { makoctl list | grep -c \"Phone can't sleep\"; }
  failing() { phonectl power status --json | python3 -c \"import json,sys; f=json.load(sys.stdin)['suspend_failing']; sys.exit(not (\$1))\"; }"
fake "$PS; $SS; : > $FAKE/state/sudo.log; echo fail > $FAKE/state/suspend; phonectl notify dismiss --all
  dark && asks 1 && [ \$(nsusp) = 1 ] && failing 'f is None' && [ \$(notices) = 0 ] \
  && asks 2 && [ \$(notices) = 1 ] && failing 'f[\"count\"] == 2 and f[\"since\"] > 0 and f[\"reason\"] == \"a600000.usb: suspend failed (error -11)\"' \
  && asks 4 && [ \$(notices) = 1 ] && failing 'f[\"count\"] >= 4' && n=\$(nsusp) && sleep 5 && [ \$((\$(nsusp) - n)) -le 2 ] \
  && phonectl power status | grep -q '^suspend FAILING: .*a600000.usb' \
  && grep -q 'suspend failed (2 in a row): a600000.usb' ~/.cache/lpl-autosuspend.log \
  && echo ok > $FAKE/state/suspend && asks \$((\$(nsusp) + 1)) && failing 'f is None' && [ \$(notices) = 0 ] \
  && grep -q 'suspend works again' ~/.cache/lpl-autosuspend.log; r=\$?; phonectl power wake; rm -f $FAKE/state/suspend; exit \$r" \
  && pass "failing suspend: notified once after two, suspend_failing in power status; cleared by a good one" \
  || fail "failing suspend (notification / status / cleared)"
# Refused (no sudo rule): the waiter ends; the second screen-off makes it two.
fake "$PS; $SS; : > $FAKE/state/sudo.log; : > $FAKE/state/sudo-fail
  dark && asks 1 && ! waiting && failing 'f is None' && phonectl power wake && dark && asks 2 && ! waiting \
  && failing 'f[\"count\"] == 2 and \"password is required\" in f[\"reason\"]' && [ \$(notices) = 1 ]; r=\$?
  rm -f $FAKE/state/sudo-fail; phonectl power wake; phonectl notify dismiss --all; rm -rf \$SS \$XDG_RUNTIME_DIR/lpl-suspend.json /tmp/lpl-resumed; exit \$r" \
  && pass "failing suspend: a refused request counts too" || fail "failing suspend (refused)"
devconf 's/^suspend_when_locked=.*/suspend_when_locked=no/'
fake "$PS; : > $FAKE/state/sudo.log; dark && sleep 4 && [ \$(nsusp) = 0 ] && ! waiting; r=\$?; phonectl power wake; exit \$r" \
  && "${SSH[@]}" 'rm -rf /tmp/lpl-ps; mkdir -p ~/.config/lpl && echo suspend_when_locked=yes > ~/.config/lpl/device.conf' \
  && fake "$PS; : > $FAKE/state/sudo.log; dark && sleep 4 && [ \$(nsusp) = 0 ] && waiting; r=\$?; phonectl power wake; exit \$r" \
  && pass "suspend when locked: off with suspend_when_locked=no; the user layer's yes counts, no battery: stays awake" || fail "suspend when locked (off / no battery)"
"${SSH[@]}" 'rm -f ~/.config/lpl/device.conf'
devconf 's/^suspend_when_locked=.*/suspend_when_locked=yes/; s/^suspend_delay=.*/suspend_delay=30/'
python3 tests/qmp.py type $'1234\n'; "${SSH[@]}" "for i in \$(seq 1 16); do pgrep -f '^python3 /usr/share/lpl/lock.py' >/dev/null || exit 0; sleep 0.5; done; exit 1" \
  || fail "unlock after the suspend-when-locked checks"

# The panel (quick.py, part of the bars process). In the VM as it is (no backlight, sound
# card or radio) it has the keyboard tile and the actions only.
quick() { "${SSH[@]}" 'phonectl quick status --json' | json "d['visible'] is $1"; }
# quickis True|False: wait up to 5 s for the panel to be open / gone
quickis() { for _ in $(seq 20); do quick "$1" && return 0; sleep 0.25; done; return 1; }
# pixel X Y: the colour of one logical pixel (sway's layout coordinates: all outputs)
pixel() { "${SSH[@]}" "export XDG_RUNTIME_DIR=/run/user/\$(id -u); export WAYLAND_DISPLAY=\$(ls \$XDG_RUNTIME_DIR | grep -m1 '^wayland-[0-9]*$')
  grim -t ppm -g '$1,$2 1x1' - | tail -c 3 | od -An -tu1"; }
"${SSH[@]}" 'phonectl status --json' | json 'd["wifi"]["available"] is False' \
  && pass "status --json has wifi (the panel's info line)" || fail "status --json: wifi"
"${SSH[@]}" ': > ~/.cache/lpl-bars.log'
BELOW=$(pixel 216 600)
"${SSH[@]}" 'phonectl quick show' && quick True && [ "$(pixel 216 600)" != "$BELOW" ] \
  && pass "quick show: the panel is up, the screen below it dimmed" || fail "quick show (~/.cache/lpl-bars.log in VM)"
"${SSH[@]}" 'phonectl quick state' | json 'd["tiles"] == ["wifi", "bt", "data", "sleep", "kbd"] and d["sleep"]["on"] is True and d["brightness"]["available"] is False and d["data"]["available"] is False' \
  && pass "quick state: what the panel shows, as JSON" || fail "quick state"
"${SSH[@]}" 'sleep 0.5; phonectl screenshot -' > out/screenshots/quick.png && [ -s out/screenshots/quick.png ] \
  && pass "screenshot -> out/screenshots/quick.png" || fail "quick settings screenshot"
"${SSH[@]}" 'phonectl quick hide' && quick False && [ "$(pixel 216 600)" = "$BELOW" ] \
  && "${SSH[@]}" 'phonectl quick toggle' && quick True && "${SSH[@]}" 'phonectl quick toggle' && quick False \
  && pass "quick hide / toggle: gone, the screen as before" || fail "quick hide / toggle"
# All controls, on the stand-ins, by pointer. With a 32 px status bar: brightness slider
# at y 96, volume 156, tiles 216 (Bluetooth, Sleep, keyboard: x 0.18, 0.5, 0.82), actions
# 285 (logical px).
devconf 's/^notch_height=.*/notch_height=32/'
# The panel runs in the bars: start them again with the stand-ins in their environment.
stopbars() { "${SSH[@]}" "pkill -f 'phonectl bar ru[n]$'; pkill -f '^python3 /usr/share/lpl/bars[.]py'; sleep 0.5"; }
stopbars; fake '(setsid phonectl bar run >/dev/null 2>&1 &)'; geo 'ws["1"]["y"] == 32'; sleep 2
qy() { awk "BEGIN{print $1/$H}"; }
qtap() { python3 tests/qmp.py tap "$1" "$(qy $2)"; sleep 0.8; }
# (then the pointer moves onto the new panel, see qmp.py move)
qopen() { fake ": > $FAKE/state/sudo.log; phonectl quick show"; sleep 0.5; python3 tests/qmp.py move 0.98 0.55; sleep 0.2; }
fake "echo 614 > $FAKE/state/backlight/test/brightness; phonectl volume set 60 >/dev/null; : > $FAKE/state/rfkill-dev"
qopen; "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/quick-full.png
qtap 0.4 96; B=$("${SSH[@]}" "cat $FAKE/state/backlight/test/brightness")
python3 tests/qmp.py drag 0.4 "$(qy 96)" 0.01 "$(qy 96)"; sleep 0.8
[ "$B" -gt 200 ] && [ "$B" -lt 500 ] && [ "$("${SSH[@]}" "cat $FAKE/state/backlight/test/brightness")" = 51 ] && quick True \
  && pass "panel: brightness follows the slider, down to the minimum" || fail "panel: brightness slider (was $B)"
vol() { "${SSH[@]}" 'phonectl volume --json' | json "$1"; }
qtap 0.75 156 && vol 'd["percent"] > 70' && qtap 0.088 156 && vol 'd["muted"]' \
  && qtap 0.4 156 && vol 'not d["muted"] and 25 < d["percent"] < 50' \
  && pass "panel: volume slider, mute button, sliding unmutes" || fail "panel: volume"
qtap 0.18 216; sleep 0.5; [ "$("${SSH[@]}" "od -An -tx1 $FAKE/state/rfkill-dev | tr -d ' \n'")" = 0000000002030100 ] && quick True \
  && pass "panel: Bluetooth tile switches it off" || fail "panel: Bluetooth tile"
# Sleep tile (ADR 0018): suspend when locked, the user's suspend_when_locked; `phonectl
# sleep` and `power status` say so. Default on (/etc/lpl/device.conf).
sleepis() { "${SSH[@]}" 'phonectl sleep status --json' | json "d['on'] is $1"; }
USERCONF='~/.config/lpl/device.conf'
"${SSH[@]}" "rm -f $USERCONF" && sleepis True && qtap 0.5 216 && sleep 0.5 && sleepis False \
  && "${SSH[@]}" "grep -qx suspend_when_locked=no $USERCONF" \
  && "${SSH[@]}" 'phonectl power status --json' | json 'd["suspend_when_locked"] is False and d["suspend_when_locked_from"] == "user"' \
  && "${SSH[@]}" 'phonectl quick state' | json 'd["sleep"]["on"] is False' \
  && "${SSH[@]}" "phonectl power status | grep -q '^suspend when locked: no .the user'" \
  && qtap 0.5 216 && sleep 0.5 && sleepis True && "${SSH[@]}" "grep -qx suspend_when_locked=yes $USERCONF && ! phonectl sleep maybe 2>/dev/null" \
  && quick True \
  && pass "panel: Sleep tile switches suspend when locked off and on (user layer); sleep / power status" || fail "panel: Sleep tile"
"${SSH[@]}" 'rm -f ~/.config/lpl/device.conf'
SUDOLOG="cat $FAKE/state/sudo.log"
qtap 0.82 285 && qtap 0.82 285 && quick True && [ -z "$("${SSH[@]}" "$SUDOLOG")" ] \
  && qtap 0.82 285 && qtap 0.18 285 && quickis False && [ "$("${SSH[@]}" "$SUDOLOG")" = '-n /usr/bin/systemctl reboot' ] \
  && qopen && qtap 0.82 285 && qtap 0.5 285 && quickis False && [ "$("${SSH[@]}" "$SUDOLOG")" = '-n /usr/bin/systemctl poweroff' ] \
  && pass "panel: Power… asks first (Cancel does nothing); Restart and Power off" || fail "panel: Power…"
qopen; qtap 0.5 285; quickis False && [ "$("${SSH[@]}" "$SUDOLOG")" = '-n /usr/bin/systemctl suspend' ] \
  && pass "panel: Suspend closes it and suspends" || fail "panel: Suspend"
# closing: below the panel, swipe up (from a button: nothing happens to it), status bar,
# nav bar.
qopen; qtap 0.5 600; quickis False && pass "panel: a tap below it closes it" || fail "panel: tap below"
qopen; python3 tests/qmp.py drag 0.4 "$(qy 96)" 0.8 "$(qy 96)"; sleep 0.8; quick True \
  && python3 tests/qmp.py drag 0.55 "$(qy 285)" 0.55 "$(qy 150)" && quickis False && [ -z "$("${SSH[@]}" "$SUDOLOG")" ] \
  && pass "panel: swipe up closes it; a sideways drag doesn't" || fail "panel: swipe up"
qtap 0.5 16; quickis True && sleep 0.5 && qtap 0.5 16 && quickis False \
  && pass "tap on the status bar: panel open, tap again: closed" || fail "status bar tap"
qtap 0.5 16; quickis True && sleep 0.5 && navtap 3 && quickis False && focused \
  && pass "a nav bar tap closes the panel" || fail "nav bar tap with the panel open"
qopen; qtap 0.82 216; quickis False && geo 'ws["1"]["height"] == H - 348' \
  && pass "panel: keyboard tile shows the keyboard and closes" || fail "panel: keyboard tile"
"${SSH[@]}" 'phonectl kbd hide'
qopen; qtap 0.18 285; "${SSH[@]}" "for i in \$(seq 20); do $LOCKER && break; sleep 0.5; done; $LOCKER" && quickis False \
  && "${SSH[@]}" '! phonectl quick show 2>/dev/null && ! phonectl quick toggle 2>/dev/null' && qtap 0.5 16 && quick False \
  && pass "panel: Lock locks; nothing opens over the lock screen" || fail "panel and the lock screen"
python3 tests/qmp.py type $'1234\n'; "${SSH[@]}" "for i in \$(seq 1 16); do $LOCKER || exit 0; sleep 0.5; done; exit 1" || fail "unlock after the panel's Lock"
"${SSH[@]}" 'phonectl quick show && phonectl lock' && quickis False \
  && pass "locking closes an open panel" || fail "lock with the panel open"
python3 tests/qmp.py type $'1234\n'; "${SSH[@]}" "for i in \$(seq 1 16); do $LOCKER || exit 0; sleep 0.5; done; exit 1" || fail "unlock after locking over the panel"
"${SSH[@]}" 'phonectl quick show' && python3 tests/qmp.py key power && sleep 2 && quickis False && "${SSH[@]}" "$LOCKER" \
  && pass "power button with the panel open: closed, locked" || fail "power button with the panel open"
python3 tests/qmp.py key power; sleep 1; python3 tests/qmp.py type $'1234\n'
"${SSH[@]}" "for i in \$(seq 1 16); do $LOCKER || exit 0; sleep 0.5; done; exit 1" || fail "unlock after the power button"
"${SSH[@]}" '! grep -E "CRITICAL|Traceback|Error" ~/.cache/lpl-bars.log >&2' \
  && pass "bars log after all that: no GTK criticals, no Python errors" || fail "errors in ~/.cache/lpl-bars.log"
devconf 's/^notch_height=.*/notch_height=0/'     # and the bars as the session starts them
stopbars; "${SSH[@]}" "$SWAY swaymsg -q exec 'phonectl bar run'"; geo 'ws["1"]["y"] == 0'; sleep 1

# The mobile data tile, with the mock modem of tests/fake-modem.py (the VM has none):
# with no status bar, the volume slider (the VM's sound card) and the tiles below it, the
# data tile's middle is at x 0.18, logical y 124.
mockmm() { "${ROOT[@]}" "busctl call -- org.freedesktop.ModemManager1 /org/freedesktop/ModemManager1 lpl.test.Control Set ss $1" >/dev/null; }
datais() { for _ in $(seq 20); do "${SSH[@]}" 'phonectl data status --json' | json "$1" && return 0; sleep 0.5; done; return 1; }
accent() { [ "$(pixel 30 110 | xargs)" = "224 112 0" ]; }
"${ROOT[@]}" 'systemctl stop ModemManager && systemd-run -q --collect --unit=lpl-fake-mm python3 /tmp/fake-modem.py mm' \
  && sleep 2 && mockmm 'state 8'
"${SSH[@]}" 'phonectl data apn internet.test >/dev/null && phonectl notify dismiss --all && phonectl quick show'
sleep 2; python3 tests/qmp.py move 0.98 0.55; sleep 0.2
! accent && qtap 0.18 124 && datais 'd["on"]' && sleep 3 && accent && quick True \
  && "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/quick-data.png \
  && qtap 0.18 124 && datais 'not d["on"] and not d["connecting"]' && sleep 1 && ! accent \
  && pass "panel: the mobile data tile switches data on (highlighted) and off" || fail "panel: mobile data tile"
mockmm 'delay 30'
qtap 0.18 124; datais 'd["connecting"]' && sleep 3 && ! accent \
  && "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/quick-data-connecting.png \
  && qtap 0.18 124 && datais 'not d["on"] and not d["connecting"] and d["why"] == "switched off"' \
  && pass "panel: a tap on the data tile while connecting stops it" || fail "panel: data tile while connecting"
mockmm 'delay 0'; mockmm 'state -1'
datais 'd["why"] == "no SIM"' && sleep 3 && "${SSH[@]}" 'phonectl screenshot -' > out/screenshots/quick-data-nosim.png \
  && qtap 0.18 124 && sleep 2 && datais 'not d["on"] and d["why"] == "no SIM"' && quick True \
  && pass "panel: no SIM: the tile stays off, with the reason (screenshots/quick-data*.png)" || fail "panel: data tile without a SIM"
"${SSH[@]}" 'phonectl quick hide; phonectl notify dismiss --all'
"${ROOT[@]}" 'systemctl stop lpl-fake-mm lpl-mobile-data 2>/dev/null; rm -f /var/lib/lpl/modem.conf; ip link del qmapmux0.0 2>/dev/null; systemctl restart ModemManager; sync'

# Lock screen (ADR 0012): PIN pad; the PIN goes in through the VM's keyboard (QMP) and PAM.
"${SSH[@]}" "phonectl lock && $LOCKER" \
  && pass "phonectl lock (PIN pad running)" || fail "phonectl lock (see ~/.cache/lpl-lock.log)"
"${SSH[@]}" 'phonectl ssh pair 2>&1 | grep -q locked && phonectl ssh import gh:x 2>&1 | grep -q locked' \
  && pass "phonectl ssh: refused while locked" || fail "phonectl ssh while locked"
"${SSH[@]}" 'sleep 0.5; phonectl screenshot -' > out/screenshots/lock.png && [ -s out/screenshots/lock.png ] \
  && pass "screenshot -> out/screenshots/lock.png" || fail "lock screenshot"
TALLY='stat -c %s /var/lib/lpl/faillock/phone'   # pam_faillock: 64 bytes per failed attempt
python3 tests/qmp.py type $'9999\n' && sleep 4 && "${SSH[@]}" "$LOCKER && [ \$($TALLY) = 64 ]" \
  && pass "wrong PIN stays locked (faillock counts it)" || fail "wrong PIN stays locked (faillock counts it)"
python3 tests/qmp.py type $'1234\n'
"${SSH[@]}" "for i in \$(seq 1 16); do $LOCKER || exit 0; sleep 0.5; done; exit 1" \
  && "${SSH[@]}" "[ \$($TALLY) = 0 ]" \
  && pass "unlock with the PIN (PAM; tally cleared)" || fail "unlock with the PIN (PAM; tally cleared)"
# A long entry must not kill the PIN pad: its dots were wider than the lock surface and
# GTK drew a bigger buffer than sway had configured, a protocol error (12th digit, 432 px).
"${SSH[@]}" "phonectl lock && $LOCKER" && python3 tests/qmp.py type 12345678901234567890 && sleep 1 \
  && "${SSH[@]}" "$LOCKER" && python3 tests/qmp.py type $'\n' && sleep 4 && python3 tests/qmp.py type $'1234\n' \
  && "${SSH[@]}" "for i in \$(seq 1 16); do $LOCKER || exit 0; sleep 0.5; done; exit 1" \
  && pass "PIN pad: 20 digits typed, it keeps running; then the PIN unlocks" || fail "PIN pad with a long entry (~/.cache/lpl-lock.log)"

# First start of a release image (ADR 0022), here without a reboot (the whole flow on a
# release VM: make test-release): markers + no password -> the PIN pad asks for a new PIN
# twice; refused when too short or different; then set, unlocked. Then the admin
# password: the main terminal runs `phonectl setup`, nothing else opens meanwhile.
"${ROOT[@]}" ': > /var/lib/lpl/first-start && : > /var/lib/lpl/first-start-admin && usermod -p "!" phone && sync'
devconf 's/^lock_screen_timeout=.*/lock_screen_timeout=2/'   # never while choosing the PIN
# as on a first boot: sway's $term locks (the first start forces it) and starts the main
# terminal, now the setup, behind the PIN pad, before the PIN is set
"${SSH[@]}" "pkill -f '^foot -a lpl-main'; rm -f /run/user/\$(id -u)/lpl-start-locked.*; sleep 1
  $SWAY swaymsg -q exec 'phonectl lock --on-start && phonectl term'
  for i in \$(seq 1 20); do $LOCKER && pgrep -f '^foot -a lpl-main' >/dev/null && exit 0; sleep 0.5; done; exit 1" \
  && sleep 4 && "${SSH[@]}" 'phonectl power status --json' | json 'd["screen"] == "on"' && devconf 's/^lock_screen_timeout=.*/lock_screen_timeout=0/' \
  && sleep 0.5 && python3 tests/qmp.py type $'1234\n' && sleep 1 \
  && python3 tests/qmp.py type $'111111\n' && python3 tests/qmp.py type $'222222\n' && sleep 3 \
  && "${SSH[@]}" "$LOCKER" && python3 tests/qmp.py type $'25802580\n' && python3 tests/qmp.py type $'25802580\n' \
  && "${SSH[@]}" "for i in \$(seq 1 20); do $LOCKER || break; sleep 0.5; done; ! $LOCKER && [ ! -e /var/lib/lpl/first-start ]" \
  && "${ROOT[@]}" 'python3 -c "import pam,sys; sys.exit(not pam.authenticate(\"phone\", \"25802580\", service=\"lpl-lock\"))"' \
  && "${ROOT[@]}" 'journalctl -b -q -t lpl-first-start | grep -q "PIN of phone set"' \
  && pass "first start: new PIN twice (4 digits and different ones refused), set, unlocked; no screen timeout" \
  || fail "first start: PIN pad sets a new PIN (~/.cache/lpl-lock.log)"
# the terminal started above runs the setup, which waited for the PIN (tmux keeps "main")
"${SSH[@]}" "P='^python3 /usr/local/bin/phonectl setup\$'
  for i in \$(seq 1 20); do pgrep -f \"\$P\" >/dev/null && break; sleep 0.5; done
  pgrep -f '^foot -a lpl-main' >/dev/null && sleep 1
  ! phonectl app open shell 2>/dev/null && ! phonectl win next 2>/dev/null && ! phonectl browser toggle 2>/dev/null \
  && ! phonectl quick show 2>/dev/null && phonectl quick status >/dev/null && phonectl kbd show \
  && grep -qx 'spawn-terminal=none' \$XDG_RUNTIME_DIR/lpl-foot.ini && phonectl setup status --json | grep -q '\"admin_pending\": true' \
  && pkill -INT -f \"\$P\" && sleep 0.5 && pgrep -f \"\$P\" >/dev/null" \
  && pass "setup: the terminal runs phonectl setup; shell, apps, browser, panel refused; Ctrl-C ignored" \
  || fail "setup: terminal and gate (ADR 0022)"
"${SSH[@]}" 'phonectl screenshot -' > out/screenshots/setup.png
# too short, the PIN, two different ones: asked again; then set
for pw in abc 25802580; do python3 tests/qmp.py type "$pw"$'\n'; sleep 0.5; python3 tests/qmp.py type "$pw"$'\n'; sleep 2; done
python3 tests/qmp.py type $'adminpass1\n'; sleep 0.5; python3 tests/qmp.py type $'adminpass2\n'; sleep 1
TZ0=$("${SSH[@]}" 'phonectl timezone')
"${SSH[@]}" 'phonectl setup status --json | grep -q "\"admin_pending\": true"' \
  && python3 tests/qmp.py type $'adminpass1\n' && sleep 0.5 && python3 tests/qmp.py type $'adminpass1\n' \
  && sleep 2 && "${SSH[@]}" "pgrep -f '^python3 /usr/local/bin/phonectl setup\$' >/dev/null && ! tmux list-clients -t main 2>/dev/null | grep -q ." \
  && python3 tests/qmp.py type $'Nowhere/Atlantis\n' && sleep 1 \
  && "${SSH[@]}" "pgrep -f '^python3 /usr/local/bin/phonectl setup\$' >/dev/null && [ \"\$(phonectl timezone)\" = '$TZ0' ]" \
  && python3 tests/qmp.py type $'\n' \
  && "${SSH[@]}" "for i in \$(seq 1 20); do [ ! -e /var/lib/lpl/first-start-admin ] && tmux list-clients -t main 2>/dev/null | grep -q . && break; sleep 0.5; done
  phonectl setup status --json | grep -q '\"admin_pending\": false' && echo adminpass1 | sudo -S -p '' true 2>/dev/null \
  && ! echo 25802580 | sudo -S -p '' true 2>/dev/null && phonectl app list >/dev/null && tmux list-clients -t main | grep -q . \
  && ! grep -q spawn-terminal \$XDG_RUNTIME_DIR/lpl-foot.ini" \
  && "${ROOT[@]}" 'journalctl -b -q -t lpl-first-start | grep -q "admin (root) password set"' \
  && [ "$("${SSH[@]}" 'phonectl timezone')" = "$TZ0" ] \
  && pass "setup: short / PIN / different refused; root's password set; time zone asked: a wrong name asked again, Enter keeps $TZ0; then tmux" \
  || fail "setup: admin password (see out/screenshots/setup.png)"
"${ROOT[@]}" 'rm -f /var/lib/lpl/first-start /var/lib/lpl/first-start-admin; echo phone:1234 | chpasswd; usermod -p "*" root
  faillock --user root --reset; rm -f /var/lib/lpl/faillock/phone; sync'
"${SSH[@]}" "! $LOCKER" || { python3 tests/qmp.py type $'1234\n'; sleep 2; }

# Power button (ADR 0018): the VM's keyboard sends the power key. powerstate SCREEN LOCKED
powerstate() { "${SSH[@]}" "for i in \$(seq 1 20); do phonectl power status --json | python3 -c 'import json,sys; s=json.load(sys.stdin); sys.exit(not (s[\"screen\"] == \"$1\" and s[\"locked\"] is $2))' && exit 0; sleep 0.5; done; phonectl power status; exit 1"; }
python3 tests/qmp.py key power && powerstate off True \
  && pass "power button: locked + screen off" || fail "power button (sway binding, phonectl power)"
python3 tests/qmp.py type 99          # typed in the dark: the lock must ignore it
sleep 1; python3 tests/qmp.py key power && powerstate on True \
  && pass "power button again: screen on, still locked" || fail "power button wakes the screen"
# Volume keys (ADR 0026): nothing while locked, 5 % a press once unlocked.
"${SSH[@]}" 'phonectl volume set 50 >/dev/null'
python3 tests/qmp.py key volumeup && python3 tests/qmp.py key volumeup && sleep 1 \
  && [ "$("${SSH[@]}" 'phonectl volume')" = 50 ] && volume_locked=ok
python3 tests/qmp.py type $'1234\n'; powerstate on False \
  && pass "input while the screen was off is ignored; the PIN unlocks" || fail "lock ignores input while the screen is off"
python3 tests/qmp.py key volumeup && sleep 1 && [ "$("${SSH[@]}" 'phonectl volume')" = 55 ] \
  && python3 tests/qmp.py key volumedown && python3 tests/qmp.py key volumedown && sleep 1 \
  && [ "$("${SSH[@]}" 'phonectl volume')" = 45 ] && [ "${volume_locked:-}" = ok ] \
  && pass "volume keys: +5 / -5 when unlocked, nothing while locked" || fail "volume keys (sway bindings)"
# A reload (make sync) while the screen is off leaves it off. A PIN tapped on the pad gives
# the keyboard back to the terminal (a tap left it on the workspace; the keyboard didn't).
pintap() { for xy in "0.194 0.603" "0.5 0.603" "0.806 0.603" "0.194 0.708" "0.806 0.919"; do python3 tests/qmp.py tap $xy; sleep 0.4; done; }
# The status bar makes no status calls while the screen is off (it did, every 10 s), and
# one at once when it comes on. barpolls SECONDS: how many it started meanwhile.
barpolls() { "${SSH[@]}" "python3 - $1" <<'PY'
import glob, sys, time
seen, end = set(), time.monotonic() + float(sys.argv[1])
while time.monotonic() < end:
    for path in glob.glob("/proc/[0-9]*/cmdline"):
        try:
            if b"phonectl\0bar\0status" in open(path, "rb").read():
                seen.add(path)
        except OSError:
            pass
    time.sleep(0.03)
print(len(seen))
PY
}
devconf 's/^notch_height=.*/notch_height=32/' && "${SSH[@]}" 'phonectl bar restart'
focused && python3 tests/qmp.py key power && powerstate off True && "${SSH[@]}" 'phonectl reload' && sleep 2 && powerstate off True \
  && pass "phonectl reload (make sync) while the screen is off: it stays off" || fail "reload with the screen off"
[ "$(barpolls 12)" = 0 ] && python3 tests/qmp.py key power && [ "$(barpolls 2)" -ge 1 ] && powerstate on True \
  && pass "status bar: no status calls while the screen is off, one as it comes on" || fail "status bar while the screen is off"
pintap && powerstate on False && focused && sleep 0.5 && typed tapunlock \
  && pass "PIN tapped on the pad: unlocked, the terminal has the keyboard again" || fail "focus after a tapped unlock"
devconf 's/^notch_height=.*/notch_height=0/' && "${SSH[@]}" 'phonectl bar restart'
# PIN pad timeout: shown, screen on, no touch or key for lock_screen_timeout s (here the
# user layer's 3; the system's is 0), the screen goes off as with Power and the wait for
# autosuspend starts. Taps keep it on; after Power it counts again; 0 = never.
"${SSH[@]}" 'echo lock_screen_timeout=3 > ~/.config/lpl/device.conf && phonectl lock' \
  && for i in 1 2 3 4 5 6; do python3 tests/qmp.py tap 0.5 0.3; sleep 1; done && powerstate on True \
  && sleep 2 && powerstate off True && "${SSH[@]}" 'phonectl power status --json' | json 'd["autosuspend_waiting"]' \
  && python3 tests/qmp.py key power && powerstate on True && sleep 5 && powerstate off True \
  && "${SSH[@]}" 'echo lock_screen_timeout=0 > ~/.config/lpl/device.conf && grep -c "no input for 3 s: screen off" ~/.cache/lpl-lock.log' >/dev/null \
  && python3 tests/qmp.py key power && powerstate on True && sleep 5 && powerstate on True \
  && pass "PIN pad timeout: no input for 3 s: screen off (autosuspend waits); taps keep it on; 0: stays on" \
  || fail "PIN pad timeout (lock_screen_timeout, ~/.cache/lpl-lock.log)"
"${SSH[@]}" 'rm -f ~/.config/lpl/device.conf'
python3 tests/qmp.py type $'1234\n'; powerstate on False || fail "unlock after the PIN pad timeout check"
# Second display (ADR 0005): simulated plug (tests/vm-hotplug.py). Phone-only UI must stay
# on the built-in output; the watcher must run the on-display-connect hook.
"${SSH[@]}" 'phonectl browser toggle'; "${ROOT[@]}" 'python3 - on' < tests/vm-hotplug.py
"${SSH[@]}" 'for i in $(seq 1 10); do [ "$(phonectl display list | wc -l)" -ge 2 ] && break; sleep 0.5; done
  export SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock); I=$(phonectl display internal)
  phonectl display list --json | python3 -c "import json,sys; sys.exit(len(json.load(sys.stdin)) != 2)" &&
  swaymsg -t get_workspaces | python3 -c "import json,sys; sys.exit(not any(w[\"name\"] == \"1\" and w[\"output\"] == \"$I\" for w in json.load(sys.stdin)))"' \
  && geo 'ws["1"]["height"] in (H - 36, H - 316) and other and all(w == o for w, o in other)' \
  && pass "2nd display: nav bar + workspace 1 stay on the built-in output" || fail "2nd display: pinning"
"${ROOT[@]}" 'for i in $(seq 1 10); do journalctl -t lpl-hook -b -q | grep -q "on-display-connect Virtual-2" && exit 0; sleep 0.5; done; exit 1' \
  && pass "hook on-display-connect" || fail "hook on-display-connect (journalctl -t lpl-hook)"
# Docked before boot: a freshly started watcher fires on-display-connect for Virtual-2 again.
"${SSH[@]}" 'pkill -f "^python3 /usr/local/bin/phonectl watch"; SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock) swaymsg -q exec "phonectl watch"'
"${ROOT[@]}" 'for i in $(seq 1 10); do [ "$(journalctl -t lpl-hook -b -q | grep -c "on-display-connect Virtual-2")" -ge 2 ] && exit 0; sleep 0.5; done; exit 1' \
  && pass "hook on-display-connect at startup (docked before boot)" || fail "hook on-display-connect at startup"
"${SSH[@]}" 'sleep 1; phonectl screenshot -' > out/screenshots/dual.png && [ -s out/screenshots/dual.png ] \
  && pass "screenshot -> out/screenshots/dual.png" || fail "dual screenshot"
# quick settings: on the built-in screen only; unplugging a display closes it
# (the built-in output is at 0,0, the second one to its right, from x = 432)
B1=$(pixel 216 600); B2=$(pixel 600 300)
"${SSH[@]}" 'phonectl quick show' && sleep 0.5 && [ -n "$B1" ] && [ -n "$B2" ] && [ "$(pixel 216 600)" != "$B1" ] \
  && [ "$(pixel 600 300)" = "$B2" ] && pass "2nd display: the panel opens on the built-in one only" || fail "panel with a 2nd display"
"${ROOT[@]}" 'python3 - off' < tests/vm-hotplug.py
quickis False && pass "a display going away closes the panel" || fail "panel after a display change"

# Hardware keyboard hooks: unplug/replug the VM's PS/2 keyboard (driver unbind/bind);
# temporary user hooks log the events.
"${SSH[@]}" 'for e in on-keyboard-connect on-keyboard-disconnect; do d=~/.config/lpl/hooks/$e.d; mkdir -p $d
    printf "#!/bin/sh\nlogger -t lpl-hook \"%s \$1\"\n" $e > $d/90-smoke; chmod +x $d/90-smoke; done'
"${ROOT[@]}" 'echo serio0 > /sys/bus/serio/drivers/atkbd/unbind; sleep 1
  echo serio0 > /sys/bus/serio/drivers/atkbd/bind
  for i in $(seq 1 10); do L=$(journalctl -t lpl-hook -b -q)
    echo "$L" | grep -q "on-keyboard-disconnect AT Translated" && echo "$L" | grep -q "on-keyboard-connect AT Translated" && exit 0; sleep 0.5; done; exit 1' \
  && pass "hooks on-keyboard-disconnect / on-keyboard-connect" || fail "keyboard hooks (journalctl -t lpl-hook)"
"${SSH[@]}" 'rm -f ~/.config/lpl/hooks/on-keyboard-*.d/90-smoke'

# User layer (ADR 0020): a git repository since the first start. Export, wipe, import:
# a test app, its script and the history are back; secrets stay out of the archive.
"${SSH[@]}" 'cd ~/.config/lpl && git log --format=%s | grep -qx "user layer: first start" && git check-ignore -q output.conf' \
  && pass "user layer: ~/.config/lpl is a git repository (made at session start)" || fail "user layer repository (~/.cache/lpl-user.log)"
"${SSH[@]}" 'set -e; cd ~/.config/lpl; mkdir -p apps bin hooks/on-smoke.d
  printf "name = \"smoke-app\"\ntitle = \"Smoke app\"\ncommand = \"~/.local/bin/smoke-script\"\n" > apps/smoke-app.toml
  printf "#!/bin/sh\necho smoke-ok\n" > bin/smoke-script; chmod +x bin/smoke-script
  ln -sf ../../.config/lpl/bin/smoke-script ~/.local/bin/smoke-script; ln -sf /etc/hostname ~/.local/bin/smoke-outside
  git add apps/smoke-app.toml bin/smoke-script; git commit -qm "smoke: test app"
  echo "Passphrase=not-in-the-archive" > home.psk; printf "#!/bin/sh\nT=github_pat_%s\n" AAAAAAAAAAAAAAAAAAAAAAAA > hooks/on-smoke.d/10-upload
  printf "notch_height=20\nlock_on_start=yes\n" > device.conf
  phonectl font set 12 >/dev/null
  [ -z "$(git status --porcelain home.psk)" ]
  phonectl bar status --json | grep -q "\"notch_height\": 20"; phonectl lock --on-start; ! pgrep -f "^python3 /usr/share/lpl/lock.py"' \
  && pass "user device.conf: notch_height overrides, lock_on_start is ignored; .psk ignored by git" || fail "user layer settings"
# an extra package without the network: drop one from the image list for the export
"${ROOT[@]}" 'cp -p /usr/share/lpl/image-packages.txt /root/image-packages.keep && sed -i "/^nano\t/d" /usr/share/lpl/image-packages.txt'
# a received SMS in the store (ADR 0023): stays out of the archive
"${SSH[@]}" 'mkdir -p ~/.local/share/lpl && mkdir -m 700 ~/.local/share/lpl/sms && (umask 077; echo "{\"time\": null, \"number\": \"+0\", \"text\": \"sms-not-in-the-archive\"}" > ~/.local/share/lpl/sms/1.json)'
"${SSH[@]}" 'rm -f ~/smoke-export.tar.gz; phonectl user export ~/smoke-export.tar.gz' > out/user-export.log; EXPORTED=$?
"${SSH[@]}" 'rm -rf ~/.local/share/lpl/sms'
[ $EXPORTED = 0 ] && grep -q '^left out: the received SMS (1, ~/.local/share/lpl/sms)$' out/user-export.log \
  && "${SSH[@]}" 'tar -tzf ~/smoke-export.tar.gz | grep -v "/sms/" >/dev/null && ! tar -tzf ~/smoke-export.tar.gz | grep -q "/sms/" && ! zcat ~/smoke-export.tar.gz | grep -aq sms-not-in-the-archive' \
  && pass "phonectl user export leaves the received SMS out (and says so)" || fail "SMS in the user export (out/user-export.log)"
"${ROOT[@]}" 'cp -p /root/image-packages.keep /usr/share/lpl/image-packages.txt && sync'
[ $EXPORTED = 0 ] && "${SSH[@]}" 'python3 -c "
import json, os, tarfile
t = tarfile.open(os.path.expanduser(\"~/smoke-export.tar.gz\")); n = t.getnames()
m = json.load(t.extractfile(\"manifest.json\"))
assert m[\"packages\"] == [\"nano\"] and m[\"history\"], m
assert \"home/.config/lpl/apps/smoke-app.toml\" in n and \"home/.local/bin/smoke-script\" in n, n
bad = [x for x in n if x.endswith((\"home.psk\", \"10-upload\", \"smoke-outside\", \"output.conf\")) or \"/.git/\" in x]
assert not bad, bad
assert os.stat(os.path.expanduser(\"~/smoke-export.tar.gz\")).st_mode & 0o777 == 0o600
"' \
  && pass "phonectl user export: layer, history, extra package; no secrets, mode 0600" || fail "phonectl user export (out/user-export.log)"
# the terminal has font size 9 when the archive (12) comes back: import restarts it with 12
FOOT=$("${SSH[@]}" 'phonectl font set 9 >/dev/null && pgrep -f "^foot -a lpl-main"')
"${SSH[@]}" 'rm -rf ~/.config/lpl ~/.local/bin/smoke-script && ! phonectl app list | grep -q smoke-app && phonectl user import ~/smoke-export.tar.gz' > out/user-import.log \
  && "${SSH[@]}" "P=\$(pgrep -f '^foot -a lpl-main') && [ -n \"$FOOT\" ] && [ \"\$P\" != \"$FOOT\" ] && [ \"\$(phonectl font get)\" = 12 ] \
    && grep -qx font=monospace:size=12 \$XDG_RUNTIME_DIR/lpl-foot.ini && phonectl font get --json | grep -q '\"font\": \"monospace:size=12\"'" \
  && "${SSH[@]}" 'cd ~/.config/lpl && phonectl app list | grep -q smoke-app && [ "$(~/.local/bin/smoke-script)" = smoke-ok ] && git log --format=%s | grep -qx "smoke: test app" \
    && [ -z "$(git status --porcelain)" ] && [ -s output.conf ] && grep -qx nano packages.txt && [ ! -e home.psk ]' \
  && geo 'ws["1"]["height"] == H - 56 and ws["1"]["y"] == 20' \
  && pass "wipe + phonectl user import: test app, script, history, settings and font size back, reloaded" || fail "phonectl user import (out/user-import.log)"
"${SSH[@]}" 'phonectl font set 9 >/dev/null; cd ~/.config/lpl && rm font.conf apps/smoke-app.toml bin/smoke-script ~/.local/bin/smoke-script ~/.local/bin/smoke-outside device.conf packages.txt
  rm -rf ~/smoke-export.tar.gz ~/.local/state/lpl; git add -A; git commit -qm "smoke: clean up"; phonectl bar restart'
geo 'ws["1"]["y"] == 0' || fail "user layer cleanup"

# Lock after reboot (ADR 0014): with lock_on_start=yes the session starts at the PIN pad;
# the main terminal and the bars start only once the lock holds (marker written by
# phonectl lock --on-start), hidden behind it. One reboot of the VM, then back to "no".
devconf 's/^lock_on_start=.*/lock_on_start=yes/; s/^browser_preload=.*/browser_preload=yes/'
BOOT=$("${SSH[@]}" 'cat /proc/sys/kernel/random/boot_id')
"${SSH[@]}" 'phonectl power restart' 2>/dev/null
sleep 5
for _ in $(seq 1 60); do "${SSH[@]}" true 2>/dev/null && break; sleep 2; done
NEWBOOT=$("${SSH[@]}" 'cat /proc/sys/kernel/random/boot_id')
[ -n "$NEWBOOT" ] && [ "$NEWBOOT" != "$BOOT" ] && pass "phonectl power restart (as phone) reboots" || fail "phonectl power restart"
[ -n "$HOSTKEY" ] && [ "$("${SSH[@]}" 'cat /etc/ssh/ssh_host_ed25519_key.pub')" = "$HOSTKEY" ] \
  && pass "SSH host key kept across the reboot" || fail "SSH host key changed across a reboot"
"${SSH[@]}" 'grep -q "^echo lpl-history-probe" ~/.bash_history' \
  && pass "bash history kept across the reboot" || fail "bash history lost at reboot"
# Sample the bars, then the marker (that order), from sway's start until the lock holds:
# before the marker there must be no bars. SSH often comes up just before the lock holds,
# so there may be few or no samples; the fail-closed check below is the deterministic one.
"${SSH[@]}" "R=/run/user/\$(id -u); n=0; for i in \$(seq 1 600); do
    ls \$R/sway-ipc.*.sock >/dev/null 2>&1 || { sleep 0.05; continue; }
    $BARS; B=\$?
    ls \$R/lpl-start-locked.* >/dev/null 2>&1 && break
    [ \$B != 0 ] || { echo 'bars running before the lock'; exit 1; }
    ! pgrep -x firefox-esr >/dev/null || { ls \$R/lpl-start-locked.* >/dev/null 2>&1 && break; echo 'browser preloaded before the lock'; exit 1; }
    n=\$((n + 1)); sleep 0.05; done
  echo \"\$n samples before the lock\"; ls \$R/lpl-start-locked.* >/dev/null 2>&1
  for i in \$(seq 1 40); do $BARS && exit 0; sleep 0.25; done; exit 1" \
  && pass "lock_on_start=yes: no bars until the lock holds" || fail "lock_on_start=yes: no bars until the lock holds"
"${SSH[@]}" "for i in \$(seq 1 40); do $LOCKER && break; sleep 0.5; done; $LOCKER || exit 1
  for i in \$(seq 1 20); do F=\$(pgrep -f '^foot -a lpl-main') && break; sleep 0.5; done
  python3 -c \"import glob,os,sys; m=float(open(glob.glob('/run/user/%d/lpl-start-locked.*' % os.getuid())[0]).read())
f=int(open('/proc/\$F/stat').read().rsplit(')',1)[1].split()[19]) / os.sysconf('SC_CLK_TCK'); sys.exit(not f >= m - 0.01)\"" \
  && pass "lock_on_start=yes: boots to the PIN pad (terminal only after the lock)" || fail "lock_on_start=yes: boots to the PIN pad"
"${SSH[@]}" 'sleep 0.5; phonectl screenshot -' > out/screenshots/boot-lock.png && [ -s out/screenshots/boot-lock.png ] \
  && pass "screenshot -> out/screenshots/boot-lock.png" || fail "boot lock screenshot"
python3 tests/qmp.py type $'1234\n'
"${SSH[@]}" "for i in \$(seq 1 20); do ! $LOCKER && tmux has-session -t main 2>/dev/null && exit 0; sleep 0.5; done; exit 1" \
  && pass "PIN unlocks the session (terminal running)" || fail "PIN unlocks the session"
geo 'b is not None and b["workspace"] == "web" and not b["visible"]' \
  && pass "session start: browser preloaded, hidden (browser_preload=yes)" || fail "session start: browser preload"
# Fail closed: a new session (swaymsg exit -> getty autologin) whose locker can't lock
# (lock.py hidden by a bind mount) gets no terminal and no bars. The compositor's PID is
# the oldest "sway" (pgrep -o): its children carry that name until they exec, which
# failed this check now and then in CI.
"${ROOT[@]}" 'mount --bind /dev/null /usr/share/lpl/lock.py'
"${SSH[@]}" "P=\$(pgrep -ox sway)
  SWAYSOCK=\$(ls /run/user/\$(id -u)/sway-ipc.*.\$P.sock) swaymsg exit >/dev/null 2>&1
  for i in \$(seq 1 60); do N=\$(pgrep -ox sway) && [ \"\$N\" != \"\$P\" ] && break; sleep 0.5; done
  S=; for i in \$(seq 1 20); do S=\$(ls /run/user/\$(id -u)/sway-ipc.*.\$N.sock 2>/dev/null) && break; sleep 0.5; done
  sleep 5
  SWAYSOCK=\$S phonectl app open shell >/dev/null 2>&1 && { echo 'app open started a terminal without the lock'; exit 1; }
  [ -n \"\$S\" ] && ! $BARS && ! pgrep -f '^foot -a lpl-main' >/dev/null && ! $LOCKER && exit 0
  echo \"old sway \$P, new \$N, socket '\$S'\"; pgrep -af 'bars.py|lock.py|^foot'; exit 1" \
  && pass "locking fails at start: no terminal, no bars (fail closed)" || fail "locking fails at start: fail closed"
"${ROOT[@]}" 'umount /usr/share/lpl/lock.py'
# sync: the VM is killed right after the test; the image must keep "no" for the next run.
devconf 's/^lock_on_start=.*/lock_on_start=no/; s/^browser_preload=.*/browser_preload=no/'


# Suspend tests are the very last: after a suspend the VM's virtio-gpu no longer takes the
# second display, and once the session was unlocked the next shutdown hangs (also with
# lpl-sleep.service disabled: the VM, not the service; 2026-11-28). The cause, and why the
# suspends below stop short of the devices: below. Still last. A fresh session first.
"${SSH[@]}" 'P=$(pgrep -ox sway); SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.$P.sock) swaymsg exit >/dev/null 2>&1
  for i in $(seq 1 80); do N=$(pgrep -ox sway) && [ "$N" != "$P" ] && pgrep -f "^foot -a lpl-main" >/dev/null && pgrep -f "^python3 /usr/share/lpl/bars.py" >/dev/null && exit 0; sleep 0.5; done; exit 1' \
  || fail "new session before the suspend tests"
sleep 2
# The suspends below go all the way (logind, lpl-sleep.service, sleep-hook.sh, systemd
# freezing the user sessions, the kernel's console switch and freezing all tasks, "PM:
# suspend entry / exit", the resume hooks) but stop short of the devices: pm_test=freezer,
# the kernel waits 5 s and resumes by itself. A full suspend resets the VM's virtio-gpu,
# whose driver (6.12) has no freeze / restore: its queues are never set up again, so
# the GPU commands after it are never answered, and once the queue is full sway's next
# modeset hangs in the kernel for good (virtio_gpu_queue_fenced_ctrl_buffer). That failed
# 2 of 3 full runs in session 41 (QEMU 6.2; CI's 8.2 never hit it); reproduced with only
# this tail on a fresh VM (session 42). The devices' suspend and the wake: on the phone.
"${ROOT[@]}" 'echo freezer > /sys/power/pm_test && grep -q "\[freezer\]" /sys/power/pm_test' \
  || fail "pm_test=freezer for the suspend tests"
# Suspend: lpl-sleep.service locks first; screen on after.
# sleep-hook.sh locks VT switching while asleep (the kernel's switch to its text console
# 63 lit the phone's panel). The VM's kernel doesn't switch even without the lock
# (virtio-gpu, tried 2026-12-03), so here: lock and unlock without an error, and logind
# (debug level logs VT changes) saw no switch. The switch itself: checked on the phone.
SINCE=$("${SSH[@]}" 'date +%s')
"${ROOT[@]}" 'systemctl service-log-level systemd-logind debug'
"${SSH[@]}" 'systemd-run --user --quiet --on-active=1s --timer-property=AccuracySec=100ms /usr/local/bin/phonectl suspend'
sleep 12; python3 tests/qmp.py wake 2>/dev/null   # (pm_test resumes by itself; a no-op then)
for _ in $(seq 1 30); do "${SSH[@]}" true 2>/dev/null && break; sleep 2; python3 tests/qmp.py wake 2>/dev/null; done
powerstate on True && "${ROOT[@]}" "J=\$(journalctl -b --since @$SINCE -o short-monotonic --no-pager)
  L=\$(echo \"\$J\" | grep -n -m1 'Finished lpl-sleep.service' | cut -d: -f1); P=\$(echo \"\$J\" | grep -n -m1 'PM: suspend entry' | cut -d: -f1)
  echo \"\$J\" | grep -q 'PM: suspend exit' && [ -n \"\$L\" ] && [ \"\$L\" -lt \"\$P\" ]" \
  && pass "phonectl suspend: locked before sleeping; screen on and still locked after resume" || fail "lock before suspend"
"${ROOT[@]}" "systemctl service-log-level systemd-logind info; J=\$(journalctl -b --since @$SINCE --no-pager)
  echo \"\$J\" | grep -q 'PM: suspend exit' && ! echo \"\$J\" | grep -q 'VT changed to 63' && ! echo \"\$J\" | grep -q \"can't .*lock VT switching\"" \
  && pass "suspend: VT switching locked and unlocked without an error, no switch to the text console" || fail "suspend: VT switching lock / text console"
python3 tests/qmp.py type $'1234\n'; powerstate on False || fail "unlock after resume"
# Fail closed: if the lock can't hold (lock.py hidden by a bind mount), no suspend.
SINCE=$("${SSH[@]}" 'date +%s')
"${ROOT[@]}" "mount --bind /dev/null /usr/share/lpl/lock.py; systemctl suspend >/dev/null 2>&1; sleep 5
  umount /usr/share/lpl/lock.py; systemctl reset-failed lpl-sleep 2>/dev/null
  J=\$(journalctl -b --since @$SINCE --no-pager); echo \"\$J\" | grep -q 'lpl-sleep.service: Failed' && ! echo \"\$J\" | grep -q 'PM: suspend entry'" \
  && pass "lock fails: no suspend (fail closed)" || fail "suspend without a lock (fail closed)"
# Suspend when locked, real suspends (a made-up battery, delay 20 s; pm_test=freezer, see
# above): woken by other than Power, the phone stays locked and dark and suspends again;
# on USB power it stays awake. What is checked is read without sway.
# Power and the PIN after such a wake: the stand-in checks above and on the phone.
# After a wake the VM sleeps again within seconds: one SSH call each (as root, with
# keepalives and a timeout, so a suspend can't leave it hanging) reads what is checked.
devconf 's/^suspend_delay=.*/suspend_delay=20/'
RS=("${SSHBASE[@]}" -o ServerAliveInterval=2 -o ServerAliveCountMax=2 root@127.0.0.1)
SINCE=$("${SSH[@]}" 'date +%s')
# woke WHAT: run WHAT as root first, then print the suspends since SINCE and "dark-locked"
# (the screen-off flag is there and the lock runs)
woke() { for _ in $(seq 1 30); do OUT=$(timeout 30 "${RS[@]}" "$1; journalctl -b --since @$SINCE --no-pager | grep -c 'PM: suspend entry'
  ls /run/user/\$(id -u phone)/lpl-screen-off.* >/dev/null 2>&1 && pgrep -f '^python3 /usr/share/lpl/lock.py' >/dev/null && echo dark-locked; true") && return 0
  sleep 2; python3 tests/qmp.py wake 2>/dev/null; done; return 1; }
# state N: N suspends so far, dark and locked (from the last woke)
state() { [ "$(echo "$OUT" | head -1)" $1 ] && [ "$(echo "$OUT" | tail -1)" = dark-locked ]; }
"${SSH[@]}" 'F=/tmp/lpl-ps; mkdir -p $F/bat $F/usb && echo Battery > $F/bat/type && echo Discharging > $F/bat/status
  echo USB > $F/usb/type && echo 0 > $F/usb/online && LPL_POWER_SUPPLY=$F phonectl power blank >/dev/null'
sleep 32; python3 tests/qmp.py wake 2>/dev/null
woke true && state "= 1" \
  && pass "suspend when locked: suspended after the delay; woken by other than Power, stays dark and locked" || fail "suspend when locked (real suspend): $OUT"
sleep 32; python3 tests/qmp.py wake 2>/dev/null
woke 'echo 1 > /tmp/lpl-ps/usb/online' && state "-ge 2" && N=$(echo "$OUT" | head -1) && sleep 28 && woke true && state "= $N" \
  && pass "suspend when locked: woken dark, suspends again; on USB power stays awake" || fail "suspend when locked (again / USB): $OUT"
# The real kernel's counters, as phone reads them: those suspends were judged good ones
# (the state file is written, and empty; read without sway, as above).
woke "runuser -u phone -- sh -c '[ \$(cat /sys/power/suspend_stats/success) -ge 2 ] && cat /sys/power/suspend_stats/failed_suspend_noirq >/dev/null' && grep -qx '{}' /run/user/\$(id -u phone)/lpl-suspend.json" \
  && pass "failing suspend: the kernel's suspend_stats readable as phone; real suspends aren't failures" \
  || fail "failing suspend: real suspend_stats"
woke 'rm -rf /tmp/lpl-ps' || fail "suspend when locked: clean-up"
devconf 's/^suspend_delay=.*/suspend_delay=30/; s/^lock_screen_timeout=.*/lock_screen_timeout=30/'
"${SSH[@]}" sync

# On failure keep the evidence: sway logs of this and earlier sessions + journal warnings.
if [ $FAILED -ne 0 ]; then
  { "${SSH[@]}" 'cd ~/.cache && tail -n +1 sway.log* lpl-*.log*'
    "${ROOT[@]}" 'journalctl -b -q --no-pager -o short-monotonic | grep -v -e sshd -e "sudo\[" -e pam_env'
  } > out/smoke-failure.log 2>&1 && echo "logs: out/smoke-failure.log"
fi
[ $FAILED -eq 0 ] && echo "ALL PASSED" || echo "SOME CHECKS FAILED"
exit $FAILED
