#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Stop the VM(s) started by run-vm.sh — by PID file only, never by process name
# (`pkill qemu-system-x86` would also kill debos' build VM inside its container).
#   stop-vm.sh [amd64|arm64|all]   (default: all)
set -uo pipefail
cd "$(dirname "$0")/.."

case "${1:-all}" in
  amd64) FILES=(out/qemu.pid) ;;
  arm64) FILES=(out/arm64/qemu.pid) ;;
  all)   FILES=(out/qemu.pid out/arm64/qemu.pid) ;;
  *) echo "usage: $0 [amd64|arm64|all]" >&2; exit 2 ;;
esac

for f in "${FILES[@]}"; do
  [ -s "$f" ] || continue
  pid=$(cat "$f")
  # Only a QEMU that wrote this very PID file (a stale file may name another process).
  if tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -q -- "-pidfile $f "; then
    kill "$pid" && echo "stopped VM $pid ($f)"
    for _ in $(seq 1 50); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
  fi
  rm -f "$f"
done
