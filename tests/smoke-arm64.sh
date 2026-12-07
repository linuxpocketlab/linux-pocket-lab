#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# arm64 build check (gate to phase 1): boot out/arm64/ (make image-arm64) headless in
# qemu-system-aarch64 (TCG, slow) and run basic checks. Not part of `make test`.
set -uo pipefail
cd "$(dirname "$0")/.."

SSH=(ssh -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
     -o ConnectTimeout=5 -o BatchMode=yes -o LogLevel=ERROR phone@127.0.0.1)
FAILED=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAILED=1; }

if "${SSH[@]}" true 2>/dev/null; then
  echo "A VM is already running on port 2222 — stop it first." >&2; exit 2
fi

START=$SECONDS
bash scripts/run-vm.sh --arm64 --headless &
VM=$!
trap 'bash scripts/stop-vm.sh arm64 >/dev/null; kill $VM 2>/dev/null; wait $VM 2>/dev/null' EXIT

echo "Waiting for SSH (emulated, can take minutes)..."
for _ in $(seq 1 120); do "${SSH[@]}" true 2>/dev/null && break; kill -0 $VM 2>/dev/null || break; sleep 5; done   # stop if QEMU died
"${SSH[@]}" true 2>/dev/null && pass "ssh after $((SECONDS - START)) s" \
  || { fail "ssh (see out/arm64/serial.log)"; exit 1; }

"${SSH[@]}" 'uname -m' | grep -qx aarch64 && pass "uname -m = aarch64" || fail "uname -m = aarch64"
"${SSH[@]}" '. /etc/os-release; [ "$NAME" = "Linux Pocket Lab" ] && [ "$ID" = debian ] && [ "$VARIANT_ID" = lpl ] && case "$PRETTY_NAME" in "Linux Pocket Lab (Debian "*) ;; *) exit 1 ;; esac && [ "$(hostname)" = lpl ] && dpkg-divert --list /usr/lib/os-release | grep -q os-release.debian' \
  && pass "os-release: Linux Pocket Lab (ID debian, diverted), hostname lpl" || fail "os-release / hostname (image/os-release.sh, ADR 0025)"
IMAGE=$("${SSH[@]}" '. /etc/os-release; echo "$IMAGE_ID $IMAGE_VERSION $BUILD_ID"')
[[ $IMAGE =~ ^lpl-arm64\ ([0-9a-f]{40}(-dirty)?|unknown)\ ([0-9]+|local)$ ]] \
  && pass "image identity in os-release ($IMAGE)" || fail "image identity: '$IMAGE' (image/os-release.sh)"
"${SSH[@]}" '. /etc/os-release; for s in $VERSION_CODENAME $VERSION_CODENAME-updates $VERSION_CODENAME-security; do grep -q "^deb .* $s main" /etc/apt/sources.list || exit 1; done' \
  && pass "apt sources: release + -updates + -security" || fail "apt sources: release + -updates + -security (rootfs.yaml)"

"${SSH[@]}" 'systemctl is-enabled -q systemd-timesyncd && for i in $(seq 1 180); do systemctl is-active -q systemd-timesyncd && exit 0; sleep 1; done; exit 1' \
  && pass "time sync: systemd-timesyncd enabled and running" || fail "time sync: systemd-timesyncd (ADR 0016)"
HOUT=$("${SSH[@]}" 'python3 -' < tests/hardening.py 2>&1) \
  && pass "hardening: TIOCSTI refused; ptrace only on own descendants (sysctl.d)" \
  || { fail "hardening sysctls (90-lpl-hardening.conf)"; echo "$HOUT"; }
"${SSH[@]}" 'for i in $(seq 1 180); do pgrep -x sway >/dev/null && exit 0; sleep 1; done; exit 1' \
  && pass "sway running after $((SECONDS - START)) s" || fail "sway running (see ~/.cache/sway.log in VM)"

# phonectl needs sway's IPC socket, which appears a moment after the process.
"${SSH[@]}" 'for i in $(seq 1 60); do phonectl status --json >/dev/null 2>&1 && break; sleep 2; done; phonectl status --json' \
  | python3 -m json.tool >/dev/null \
  && pass "phonectl status --json after $((SECONDS - START)) s" || fail "phonectl status --json"

"${SSH[@]}" 'for i in $(seq 1 60); do phonectl bar status --json | grep -q "\"running\": true" && exit 0; sleep 2; done; exit 1' \
  && pass "status/nav bars running" || fail "bars (~/.cache/lpl-bars.log)"

"${SSH[@]}" 'phonectl firewall status --json' \
  | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(not (d["loaded"] and d["enabled"]))' \
  && pass "firewall loaded at boot (ADR 0024)" || fail "firewall (systemctl status nftables)"

mkdir -p out/screenshots
"${SSH[@]}" 'sleep 5; phonectl screenshot -' > out/screenshots/arm64.png && [ -s out/screenshots/arm64.png ] \
  && pass "screenshot -> out/screenshots/arm64.png" || fail "screenshot"

[ $FAILED -eq 0 ] && echo "ALL PASSED" || echo "SOME CHECKS FAILED"
exit $FAILED
