#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Wi-Fi on the OnePlus 6 image (ADR 0013 / ADR 0004): iwd alone, with its own DHCP and
# DNS via systemd-resolved. iwd, wireless-regdb and /etc/iwd/main.conf come from
# rootfs.yaml + image/overlay (all images, session 14). Since the trim (ADR 0013) no
# NetworkManager comes with the device packages; this checks that nothing else drives
# wlan0 (until then NetworkManager was installed and masked here).
set -eu

grep -qx 'EnableNetworkConfiguration=true' /etc/iwd/main.conf \
  || { echo "setup-wifi: /etc/iwd/main.conf without EnableNetworkConfiguration=true" >&2; exit 1; }
systemctl is-enabled -q iwd.service \
  || { echo "setup-wifi: iwd.service not enabled (rootfs.yaml)" >&2; exit 1; }
for p in network-manager wpasupplicant connman; do
  ! dpkg-query -W -f '${Status}\n' "$p" 2>/dev/null | grep -q 'install ok installed' \
    || { echo "setup-wifi: $p installed: it would fight iwd over wlan0 (ADR 0013 trim)" >&2; exit 1; }
done
echo "setup-wifi: iwd alone, no NetworkManager / wpasupplicant / connman"
