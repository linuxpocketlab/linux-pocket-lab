#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# lpl-sleep.service, as root (ADR 0018):   sleep-hook.sh pre|post
# pre: lock the graphical session before the system sleeps; fails if the lock doesn't
# hold, and then there is no suspend. post: screen on again, unless it was off before
# (then Power switches it on, or the phone suspends again: phonectl power resumed).
# The locker starts in a scope of the user's own systemd manager, because it must
# outlive this service, which stops after the resume. (A script in system-sleep/ can't
# do this: systemd freezes the user sessions before running those, sway couldn't answer.)
# VT switching is locked while the system sleeps: else the kernel switches to the text
# console 63 for the suspend and back after it (pm_prepare_console), which lights the
# panel with kernel messages, and logind takes sway's devices away meanwhile (the press
# of Power that woke the phone got lost). Locked, the kernel's switch fails and it
# suspends without one (vt_move_to_console). Boot, shutdown and panics are untouched.
set -eu
vt_switching() {     # lock | unlock: VT_LOCKSWITCH / VT_UNLOCKSWITCH on the console
  python3 -c 'import fcntl, os, sys
fd = os.open("/dev/tty0", os.O_WRONLY | os.O_NOCTTY)
fcntl.ioctl(fd, 0x560B if sys.argv[1] == "lock" else 0x560C)' "$1" \
    || echo "can't $1 VT switching" >&2
}
[ "${1:-}" = post ] && vt_switching unlock
pid=$(pgrep -ox sway) || exit 0              # no graphical session: nothing to lock
uid=$(ps -o uid= -p "$pid" | tr -d ' ')
user=$(id -un "$uid")
home=$(getent passwd "$user" | cut -d: -f6)
as_user() { runuser -u "$user" -- env HOME="$home" XDG_RUNTIME_DIR="/run/user/$uid" "$@"; }
case "${1:-}" in
  pre)  as_user systemd-run --user --scope --collect --quiet /usr/local/bin/phonectl lock
        vt_switching lock ;;                 # last: a failed lock leaves it unlocked
  post) cut -d' ' -f1 /proc/uptime > /run/lpl-resumed     # boot clock: counts sleep
        as_user /usr/local/bin/phonectl power resumed ;;
  *) echo "usage: $0 pre|post" >&2; exit 2 ;;
esac
