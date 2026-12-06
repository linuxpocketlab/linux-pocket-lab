#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The files the sway config includes from the user's home. Run by session.sh before sway
# starts, and by `phonectl user import` after it replaced ~/.config/lpl.
# Output scale: kernel arg lpl.scale=N (the VMs set it), else /etc/lpl/device.conf
# scale= (device images), else 1.
# Output mode: kernel arg lpl.mode=WxH pins it (the VM sets it: QEMU's GTK window would
# otherwise push its own size as the preferred mode). Real devices leave it unset.
# Scale and mode apply to the built-in screen only (`phonectl display internal`, see
# /etc/lpl/device.conf); other displays get sway's defaults. The sway config pins the
# phone-only UI to $internal (ADR 0005).

SCALE=$(sed -n 's/^scale=\([0-9][0-9.]*\)[[:space:]]*$/\1/p' /etc/lpl/device.conf 2>/dev/null | tail -n 1)
SCALE=${SCALE:-1}
MODE=
for arg in $(cat "${LPL_CMDLINE:-/proc/cmdline}"); do   # LPL_CMDLINE: tests
  case "$arg" in
    lpl.scale=*) SCALE="${arg#lpl.scale=}" ;;
    lpl.mode=*)  MODE="${arg#lpl.mode=}" ;;
  esac
done

mkdir -p "$HOME/.config/lpl/sway.d"
# sway's include of sway.d/* needs at least one file
[ -e "$HOME/.config/lpl/sway.d/00-placeholder.conf" ] || \
  echo "# user sway additions go in this folder" > "$HOME/.config/lpl/sway.d/00-placeholder.conf"
INTERNAL=$(phonectl display internal 2>/dev/null)
OUT=${INTERNAL:-*}
{
  printf 'set $internal %s\n' "$OUT"
  printf 'output %s scale %s\n' "$OUT" "$SCALE"
  [ -z "$MODE" ] || printf 'output %s mode --custom %s\n' "$OUT" "$MODE"
} > "$HOME/.config/lpl/output.conf"
