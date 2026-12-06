#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Our copies of the pinned Mobian packages (ADR 0013; list with checksums:
# image/devices/oneplus-enchilada/pinned-packages.txt), from this repo's GitHub releases:
#   fetch-pinned.sh DIR          the .deb files (build-image.sh, for the OnePlus 6 builds)
#   fetch-pinned.sh --all DIR    also the source packages (.dsc + tarballs; GPL offer)
# A file already in DIR with the right SHA-256 isn't fetched again. Needs `gh` logged in
# (CI: GH_TOKEN). Exit 1 if a file is missing or wrong afterwards; build-image.sh only
# warns, since the build takes Mobian's copy while Mobian still has the version.
set -euo pipefail
cd "$(dirname "$0")/.."
LIST=image/devices/oneplus-enchilada/pinned-packages.txt
ALL=no
[ "${1:-}" = --all ] && { ALL=yes; shift; }
DIR=${1:?usage: fetch-pinned.sh [--all] DIR}
REPO=()
[ -n "${GITHUB_REPOSITORY:-}" ] && REPO=(--repo "$GITHUB_REPOSITORY")
mkdir -p "$DIR"

ok() { [ -f "$DIR/$2" ] && echo "$1  $DIR/$2" | sha256sum -c --quiet --status - ; }

bad=0
while read -r tag sum file; do
  case $tag in ''|'#'*) continue ;; esac
  [ "$ALL" = yes ] || [ "${file%.deb}" != "$file" ] || continue
  if ok "$sum" "$file"; then echo "fetch-pinned: have $file"; continue; fi
  rm -f "$DIR/$file"
  if command -v gh >/dev/null \
     && gh release download "$tag" "${REPO[@]}" --pattern "$file" --dir "$DIR" 2>&1 \
     && ok "$sum" "$file"; then
    echo "fetch-pinned: got $file ($tag)"
  else
    echo "fetch-pinned: no good copy of $file (release $tag)" >&2
    rm -f "$DIR/$file"; bad=1
  fi
done < "$LIST"
exit "$bad"
