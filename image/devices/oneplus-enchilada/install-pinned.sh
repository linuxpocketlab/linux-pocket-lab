#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Pinned Mobian packages (ADR 0013): the kernel and alsa-ucm-conf, at the versions in
# pinned-packages.txt. Runs in the chroot after the device package list (so the kernel's
# hooks find qcom-phone-utils' initramfs scripts and zz-qcom-bootimg), with the list and
# our copies (scripts/fetch-pinned.sh) in /var/cache/lpl-pinned/. For each .deb:
#   Mobian's signed index has that version with the list's SHA-256 -> from Mobian (apt
#   checks the download against the index);
#   else our copy, if its SHA-256 matches -> installed from the file;
#   else the build fails.
# Records what came from where in /usr/share/lpl/pinned-packages.txt (check-mobian-origin.py,
# check-oneplus6; and on the phone: which source package to offer).
set -eu
DIR=/var/cache/lpl-pinned
LIST=$DIR/pinned-packages.txt
PINS=/etc/apt/preferences.d/lpl-mobian
RECORD=/usr/share/lpl/pinned-packages.txt
die() { echo "install-pinned: $*" >&2; exit 1; }
[ -s "$LIST" ] || die "$LIST missing"

grep -Ev '^[[:space:]]*(#|$)' "$LIST" | awk '$3 ~ /\.deb$/' > "$DIR/debs"
[ -s "$DIR/debs" ] || die "no .deb in $LIST"
: > "$DIR/install"
printf '%s\n' "# Pinned Mobian packages in this image (ADR 0013): package, version, SHA-256 of" \
  "# the .deb, where it came from (mobian, or our copy: a release of the project's repo," \
  "# which also holds the source package)." > "$DIR/record"

while read -r tag sum file; do
  pkg=${file%%_*}
  ver=$(printf '%s' "$file" | cut -d_ -f2 | sed 's/%3a/:/')
  # the pin must hold this package at this version (on the phone too)
  awk -v P="Package: $pkg" -v V="Pin: version $ver" 'BEGIN { RS = "" }
    { n = split($0, l, "\n"); p = v = 0
      for (i = 1; i <= n; i++) { if (l[i] == P) p = 1; if (l[i] == V) v = 1 }
      if (p && v) f = 1 }
    END { exit !f }' "$PINS" || die "$PINS doesn't pin $pkg to $ver"
  mobian=$(apt-cache show "$pkg=$ver" 2>/dev/null | sed -n 's/^SHA256: //p')
  if printf '%s\n' "$mobian" | grep -qx "$sum"; then
    echo "$pkg=$ver" >> "$DIR/install"; from=mobian
  elif [ -f "$DIR/$file" ] && echo "$sum  $DIR/$file" | sha256sum -c --quiet --status -; then
    echo "$DIR/$file" >> "$DIR/install"; from="copy $tag"
  elif [ -n "$mobian" ]; then
    die "$pkg $ver: Mobian's index has SHA-256 $mobian, pinned-packages.txt $sum"
  else
    die "$pkg $ver: not in Mobian's repo any more and no good copy in $DIR (scripts/fetch-pinned.sh, release $tag)"
  fi
  echo "install-pinned: $pkg $ver from $from"
  printf '%s\t%s\t%s\t%s\n' "$pkg" "$ver" "$sum" "$from" >> "$DIR/record"
done < "$DIR/debs"

# shellcheck disable=SC2046  # one argument per line, no spaces in them
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends $(cat "$DIR/install")

while IFS="$(printf '\t')" read -r pkg ver _; do
  case $pkg in '#'*) continue ;; esac
  got=$(dpkg-query -W -f '${Version}' "$pkg")
  [ "$got" = "$ver" ] || die "$pkg: installed $got, pinned $ver"
done < "$DIR/record"
install -m 0644 "$DIR/record" "$RECORD"
rm -rf "$DIR"
cat "$RECORD"
