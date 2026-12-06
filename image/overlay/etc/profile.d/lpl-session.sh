# SPDX-License-Identifier: GPL-3.0-or-later
# Linux Pocket Lab: start the graphical session on tty1 (login shell, user phone).
if [ -z "$WAYLAND_DISPLAY" ] && [ "$(tty)" = "/dev/tty1" ] && [ "$(id -un)" = "phone" ]; then
  exec /usr/share/lpl/session.sh
fi
