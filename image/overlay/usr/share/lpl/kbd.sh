#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Start the on-screen keyboard hidden. phonectl kbd show|hide|toggle controls it.
# --hidden, not a SIGUSR1 right after start: hiding wvkbd while its surfaces are still
# being set up crashed sway 1.10.1 (use-after-free in the layer-shell popup commit
# handler, sway/desktop/layer_shell.c:366; session 10).
# wvkbd has no output option: it appears on the output that has focus when it starts
# and stays there, so focus the built-in screen first (ADR 0005).
# Layers fullwide, special (⌨ key): "fullwide" is wvkbd's default "full" plus = / + on the
# layer that has Ctr. Ctrl + a symbol only works there: wvkbd drops Ctrl on a layer switch.
KBD=wvkbd-mobintl
command -v "$KBD" >/dev/null 2>&1 || { echo "kbd.sh: $KBD not installed" >&2; exit 0; }
INTERNAL=$(phonectl display internal 2>/dev/null) && swaymsg focus output "$INTERNAL" >/dev/null
# Its own log (phonectl debug snapshot); the one before is kept across a restart. wvkbd
# prints no typed keys without -o / -O / -D: never add those.
LOG="$HOME/.cache/lpl-kbd.log"
mkdir -p "$HOME/.cache"
[ ! -e "$LOG" ] || mv -f "$LOG" "$LOG.1"
echo "$(date '+%F %T') starting $KBD" > "$LOG"
# Height in logical px: device.conf keyboard_height (empty = 280).
H=$(sed -n 's/^keyboard_height=\([0-9][0-9]*\)[[:space:]]*$/\1/p' /etc/lpl/device.conf 2>/dev/null | tail -n 1)
exec "$KBD" -H "${H:-280}" -l fullwide,special --hidden >> "$LOG" 2>&1
