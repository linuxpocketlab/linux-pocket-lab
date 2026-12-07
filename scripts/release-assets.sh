#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Attach the checked OnePlus 6 release image to a GitHub pre-release named after the commit
# and the run (arm64.yml, manual runs, after make check-oneplus6; runbook step 0).
#
#   release-assets.sh DIR          DIR = out/oneplus6 (CI: GH_TOKEN, GH_REPO, GITHUB_SHA,
#                                  GITHUB_RUN_ID, GITHUB_SERVER_URL)
#   DRY_RUN=1 release-assets.sh DIR   make the files in DIR/assets/, upload nothing
#   NAME=lpl-enchilada-firstboot …    another image set (default lpl-enchilada-release)
#
# Assets: NAME.boot.img, NAME.packages.txt, NAME.rootfs.img.zst (split into
# NAME.rootfs.img.zst.partNN if over GitHub's per-file limit; cat them together),
# SHA256SUMS.img (the unpacked images: what gets flashed) and SHA256SUMS (every other
# asset as uploaded). The release is made as a draft and published only once every file
# is up, so a half-uploaded one is never a pre-release.
# The notes name the image's IMAGE_ID, IMAGE_VERSION and BUILD_ID, read from the rootfs
# (debugfs, e2fsprogs); nothing is uploaded unless they are NAME, this commit and this run.
set -euo pipefail
DIR=${1:?usage: release-assets.sh DIR}
NAME=${NAME:-lpl-enchilada-release}
SHA=${GITHUB_SHA:-$(git rev-parse HEAD)}
RUN=${GITHUB_RUN_ID:-local}
TAG="oneplus6-release-${SHA:0:7}-run$RUN"
OUT=$DIR/assets
LIMIT=$((${LIMIT_MB:-2000} * 1024 * 1024))   # GitHub: every release asset under 2 GiB
PART=$((${PART_MB:-1900} * 1024 * 1024))     # (both only changed to test the split)
die() { echo "release-assets: $*" >&2; exit 1; }

for f in boot.img rootfs.img packages.txt; do
  [ -s "$DIR/$NAME.$f" ] || die "missing $DIR/$NAME.$f"
done
command -v zstd >/dev/null || die "zstd not installed"
DEBUGFS=$(command -v debugfs || echo /sbin/debugfs)
[ -x "$DEBUGFS" ] || die "debugfs not installed (e2fsprogs)"

# Which image the rootfs says it is: the same values the phone reports (phonectl status).
OSR=$("$DEBUGFS" -R "cat /usr/lib/os-release" "$DIR/$NAME.rootfs.img" 2>/dev/null)
value() { sed -n "s/^$1=//p" <<< "$OSR"; }
ID=$(value IMAGE_ID) VERSION=$(value IMAGE_VERSION) BUILD=$(value BUILD_ID)
if [ "$ID" != "$NAME" ] || [ "$VERSION" != "$SHA" ] || [ "$BUILD" != "$RUN" ]; then
  msg="the image says IMAGE_ID=$ID IMAGE_VERSION=$VERSION BUILD_ID=$BUILD, expected $NAME $SHA $RUN"
  [ "${DRY_RUN:-0}" = 1 ] || die "$msg"
  echo "release-assets: warning: $msg" >&2
fi
rm -rf "$OUT"; mkdir -p "$OUT"

(cd "$DIR" && sha256sum "$NAME.boot.img" "$NAME.rootfs.img") > "$OUT/SHA256SUMS.img"
cp "$DIR/$NAME.boot.img" "$DIR/$NAME.packages.txt" "$OUT/"
zstd -q -T0 -12 "$DIR/$NAME.rootfs.img" -o "$OUT/$NAME.rootfs.img.zst"
zstd -q -t "$OUT/$NAME.rootfs.img.zst"
if [ "$(stat -c %s "$OUT/$NAME.rootfs.img.zst")" -gt "$LIMIT" ]; then
  split -b "$PART" -d -a 2 "$OUT/$NAME.rootfs.img.zst" "$OUT/$NAME.rootfs.img.zst.part"
  rm "$OUT/$NAME.rootfs.img.zst"
fi
sums=$(cd "$OUT" && find . -maxdepth 1 -type f -printf '%f\n' | sort | xargs sha256sum)
echo "$sums" > "$OUT/SHA256SUMS"
ls -l "$OUT"; cat "$OUT/SHA256SUMS"

KVER=$(awk '$1 ~ /^linux-image-[0-9.]+-sdm845/ {print $1 " " $2; exit}' "$DIR/$NAME.packages.txt" || true)
RUNURL="${GITHUB_SERVER_URL:-https://github.com}/${GH_REPO:-${GITHUB_REPOSITORY:-}}/actions/runs/$RUN"
NOTES="**Early development pre-release, OnePlus 6 (enchilada, not the 6T) only.** Read the README's \"Before you start\" and \"Known issues\" first.

OnePlus 6 release image (ADR 0022: no SSH key, no password; PIN and admin password chosen at the first start).

- Commit: $SHA
- Run: $RUNURL (make check-oneplus6 passed on these files before the upload)
- Image: IMAGE_ID=$ID, IMAGE_VERSION=$VERSION, BUILD_ID=$BUILD (on the phone: phonectl status --json, \"image\")
- Kernel: ${KVER:-see the package list}

Flash: docs/flashing-oneplus6.md, step 0 (gh release download, sha256sum -c SHA256SUMS, unpack, sha256sum -c SHA256SUMS.img, make check-oneplus6 on the folder), then step 5."

[ "${DRY_RUN:-0}" = 1 ] && { printf '%s\n\nrelease-assets: DRY_RUN, would be %s\n' "$NOTES" "$TAG"; exit 0; }
[ -n "${GH_TOKEN:-}" ] || die "GH_TOKEN not set"

gh release create "$TAG" --draft --prerelease --target "$SHA" \
  --title "OnePlus 6 release ${SHA:0:7} (run $RUN): early, OnePlus 6 only" --notes "$NOTES"
files=("$OUT"/*)
gh release upload "$TAG" "${files[@]}" --clobber \
  || { echo "release-assets: upload failed, once more" >&2; sleep 30; gh release upload "$TAG" "${files[@]}" --clobber; }
# every file up, same size as here
up=$(gh release view "$TAG" --json assets -q '.assets[] | "\(.name) \(.size)"' | sort)
here=$(cd "$OUT" && for f in *; do echo "$f $(stat -c %s "$f")"; done | sort)
[ "$up" = "$here" ] || { printf 'release-assets: uploaded:\n%s\nhere:\n%s\n' "$up" "$here" >&2; die "assets differ; left as draft $TAG"; }
gh release edit "$TAG" --draft=false
echo "release-assets: published pre-release $TAG"
