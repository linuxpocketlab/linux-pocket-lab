#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Linux Pocket Lab's name in os-release (ADR 0025), all images; run in the chroot.
# ID stays debian: packages, apt tooling and scripts tell the distribution by it.
# base-files owns /usr/lib/os-release (/etc/os-release links to it): diverted, so a
# Debian point release writes os-release.debian and leaves ours. The version is read
# from Debian's file at build time. (dpkg-divert warns about renaming a file of an
# Essential package: the file is missing only until the next lines, in a build chroot.)
#   os-release.sh IMAGE_ID IMAGE_VERSION BUILD_ID      which image this is:
#     IMAGE_ID       the variant (lpl-amd64, lpl-enchilada-release, ...)
#     IMAGE_VERSION  the commit it was built from; -dirty: with uncommitted changes;
#                    unknown: not built from a git checkout
#     BUILD_ID       the CI run id; local: any other build
# The values come from scripts/build-image.sh. They describe the image as built: later
# changes on the device (apt, make sync) don't change them.
set -eu

[ $# = 3 ] || { echo "usage: os-release.sh IMAGE_ID IMAGE_VERSION BUILD_ID" >&2; exit 2; }
for v in "$@"; do
  case "$v" in
    ''|*[!a-z0-9._-]*) echo "os-release.sh: bad value '$v' (a-z 0-9 . _ - only)" >&2; exit 1 ;;
  esac
done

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
IMAGE_ID=$1
IMAGE_VERSION=$2
BUILD_ID=$3
EOF
)
chmod 0644 "$F"
[ "$(readlink -f /etc/os-release)" = "$F" ] || { echo "os-release.sh: /etc/os-release is not $F" >&2; exit 1; }
