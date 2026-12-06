#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Linux Pocket Lab's name in os-release (ADR 0025), all images; run in the chroot.
# ID stays debian: packages, apt tooling and scripts tell the distribution by it.
# base-files owns /usr/lib/os-release (/etc/os-release links to it): diverted, so a
# Debian point release writes os-release.debian and leaves ours. The version is read
# from Debian's file at build time. (dpkg-divert warns about renaming a file of an
# Essential package: the file is missing only until the next lines, in a build chroot.)
set -eu

F=/usr/lib/os-release
dpkg-divert --local --rename --divert "$F.debian" --add "$F"
(
  . "$F.debian"
  cat > "$F" <<EOF
PRETTY_NAME="Linux Pocket Lab (Debian $VERSION_ID $VERSION_CODENAME)"
NAME="Linux Pocket Lab"
ID=debian
VERSION_ID="$VERSION_ID"
VERSION="$VERSION"
VERSION_CODENAME=$VERSION_CODENAME
VARIANT="Linux Pocket Lab"
VARIANT_ID=lpl
HOME_URL="https://github.com/linuxpocketlab"
EOF
)
chmod 0644 "$F"
[ "$(readlink -f /etc/os-release)" = "$F" ] || { echo "os-release.sh: /etc/os-release is not $F" >&2; exit 1; }
