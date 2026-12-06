#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Start the Linux Pocket Lab Wayland session (called from /etc/profile.d/lpl-session.sh on tty1).
# Output scale and mode: session-files.sh.

mkdir -p "$HOME/.config/lpl" "$HOME/.cache"
sh /usr/share/lpl/session-files.sh
# the screen is on at session start (the sway config includes this; phonectl power)
echo "# written by phonectl power: the built-in screen is off (empty: on)" > "$HOME/.cache/lpl-screen.conf"
# The user layer's git repository and the agents' entry files (ADR 0020); a failure
# must not keep the session from starting.
timeout 20 phonectl user init > "$HOME/.cache/lpl-user.log" 2>&1
# the user's own scripts, for apps, hooks and key bindings (after the system's commands)
export PATH="$PATH:$HOME/.local/bin"

# A UTF-8 locale for the whole session: without one tmux and the programs in it take text
# for ASCII ("_" for every other character). A configured locale wins (login sets it from
# /etc/default/locale).
[ -n "${LC_ALL:-}${LC_CTYPE:-}${LANG:-}" ] || export LANG=C.UTF-8

# No GPU in the VM: use wlroots' software renderer.
if systemd-detect-virt -q; then
  export WLR_RENDERER=pixman
  export WLR_NO_HARDWARE_CURSORS=1
fi

# Keep the logs of the last sessions (sway.log.1 = the one before; getty restarts the
# session when sway exits, which would otherwise overwrite the evidence).
LOG="$HOME/.cache/sway.log"
for i in 2 1; do [ -e "$LOG.$i" ] && mv -f "$LOG.$i" "$LOG.$((i + 1))"; done
[ -e "$LOG" ] && mv -f "$LOG" "$LOG.1"

export XDG_CURRENT_DESKTOP=sway
# sway's own lines carry the time since its start: say when that was
echo "$(date '+%F %T %Z') lpl session start (sway's lines: time since then)" > "$LOG"
exec sway -c /etc/lpl/sway/config >> "$LOG" 2>&1
