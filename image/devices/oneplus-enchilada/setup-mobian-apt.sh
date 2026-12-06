#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Mobian apt source for device images (ADR 0013). Runs in the chroot after Debian's
# mobian-archive-keyring is installed; the pins come with the device overlay
# (/etc/apt/preferences.d/lpl-mobian) before any Mobian package is installed.
#   setup-mobian-apt.sh SUITE      (trixie: our Debian stable base)
set -eu
SUITE=${1:?usage: setup-mobian-apt.sh SUITE}
KEYRING=/usr/share/keyrings/mobian-archive-keyring.gpg
[ -s "$KEYRING" ] || { echo "setup-mobian-apt: $KEYRING missing" >&2; exit 1; }

# The keyring package ships this file (Suites: trixie, deb + deb-src); Mobian's own
# recipes edit it in place too. Ours: binary packages only, plus the update pocket
# (the kernel stays pinned to trixie's version: overlay/etc/apt/preferences.d/lpl-mobian).
cat > /etc/apt/sources.list.d/mobian.sources <<EOF
Types: deb
URIs: https://repo.mobian.org/
Suites: $SUITE $SUITE-updates
Components: main
Signed-By: $KEYRING
EOF

# Debian non-free-firmware: firmware-qcom-soc and firmware-atheros (qcom-support-common),
# on every Debian line (release, -updates, -security from rootfs.yaml).
sed -i -E 's/^(deb .* main)$/\1 non-free-firmware/' /etc/apt/sources.list
if [ "$(grep -c "^deb .* $SUITE" /etc/apt/sources.list)" -lt 3 ] \
   || grep '^deb ' /etc/apt/sources.list | grep -qv 'non-free-firmware$'; then
  echo "setup-mobian-apt: expected 3 Debian lines with non-free-firmware:" >&2
  cat /etc/apt/sources.list >&2; exit 1
fi
echo "setup-mobian-apt: sources:"; cat /etc/apt/sources.list /etc/apt/sources.list.d/mobian.sources
