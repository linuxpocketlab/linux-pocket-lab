#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Run in the chroot as the last step of every target recipe (ADR 0022; own builds too,
# owner 2026-11-30): the image gets its machine-id on the first boot, so phones flashed
# from one image don't share it (USB gadget MACs, DHCP ids).
#   - /etc/machine-id empty: systemd makes one on the first boot and keeps it
#     (machine-id(5)); the copy D-Bus keeps is removed
#   - systemd-firstboot masked: on a first boot it would ask for locale, keymap, time
#     zone and root password on the console and wait there
#   - presets: a first boot enables units by preset (Debian's 90-systemd.preset, e.g.
#     systemd-networkd-wait-online); "disable *" keeps the image's own set
#   - /usr/lib/clock-epoch, empty, made now: at boot systemd moves a clock that is behind
#     its mtime forward to it (systemd(1), "System clock epoch"). A phone without a set
#     RTC otherwise starts at systemd's own build date (April 2026 on the OnePlus 6)
#     until time sync, and HTTPS to newer certificates fails until then (session 48)
set -eu
: > /etc/machine-id
rm -f /var/lib/dbus/machine-id
systemctl mask systemd-firstboot.service
install -d /etc/systemd/system-preset
printf '%s\n' '# Linux Pocket Lab (image/first-boot-id.sh): the first boot enables nothing by' \
  '# presets; the image has the units it needs enabled already.' 'disable *' \
  > /etc/systemd/system-preset/00-lpl.preset
rm -f /usr/lib/clock-epoch && : > /usr/lib/clock-epoch
[ -f /usr/lib/clock-epoch ] && [ ! -s /etc/machine-id ] && [ "$(readlink /etc/systemd/system/systemd-firstboot.service)" = /dev/null ]
echo "first-boot-id.sh: machine-id empty (made on the first boot), systemd-firstboot masked, clock-epoch $(date -u -r /usr/lib/clock-epoch +%FT%TZ)"
