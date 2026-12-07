#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Build the image + kernel/initrd with debos:
#   build-image.sh [amd64]   out/lpl-amd64.img, out/vmlinuz, out/initrd.img (dev VM)
#   build-image.sh arm64     out/arm64/lpl-arm64.img, vmlinuz, initrd.img (QEMU virt;
#                            arm64 binaries run via qemu-user-static inside debos' VM)
#   build-image.sh oneplus6  out/oneplus6/lpl-enchilada.{boot,rootfs}.img + .packages.txt
#                            (OnePlus 6, image/devices/oneplus-enchilada/; not flashed)
#   build-image.sh oneplus6-firstboot   same, lpl-enchilada-firstboot.*: lock_on_start=no
#   build-image.sh oneplus6-release     same, lpl-enchilada-release.*: the release variant
#                            (ADR 0022): no SSH key, no password, PIN at first start
#   build-image.sh amd64-release        the release variant as a VM: out/release/
#                            (make test-release boots it and does the first start)
#   DEBOS_RUNNER  auto (default) | native | docker      (ADR 0008)
#                 auto = host debos if usable, else the upstream debos container
#   DEBOS_IMAGE   container image (default: pinned digest, 2026-11-03 build; ADR 0008)
#   DEBOS_ARGS    extra debos flags, e.g. DEBOS_ARGS="-v --show-boot"
#   LPL_TIMEZONE  the image's time zone (default: this machine's, ADR 0019; release
#                 variants: Etc/UTC, nothing of the build machine)
# Into the image's os-release (image/os-release.sh): IMAGE_ID (the variant), IMAGE_VERSION
# (this checkout's commit, -dirty with uncommitted or untracked files, unknown without
# git) and BUILD_ID (CI: GITHUB_RUN_ID, else local).
# Fails if debos exits 0 without producing the artifacts (old debos can do that).
set -euo pipefail
cd "$(dirname "$0")/.."

TARGET=${1:-amd64}
VARS=()
RELEASE=no
case "$TARGET" in
  amd64|arm64|amd64-release)
    OUT=out RECIPE=image/amd64-vm.yaml
    [ "$TARGET" = arm64 ] && OUT=out/arm64 RECIPE=image/arm64-qemu.yaml
    [ "$TARGET" = amd64-release ] && OUT=out/release RELEASE=yes
    ARTIFACTS=(lpl-${TARGET%-release}.img vmlinuz initrd.img)
    VARS=(-t release:"$RELEASE" -t imageid:"lpl-$TARGET") ;;
  oneplus6|oneplus6-firstboot|oneplus6-release)
    OUT=out/oneplus6 RECIPE=image/devices/oneplus-enchilada/oneplus-enchilada.yaml
    NAME=lpl-enchilada FIRSTBOOT=no
    [ "$TARGET" = oneplus6-firstboot ] && NAME=lpl-enchilada-firstboot FIRSTBOOT=yes
    [ "$TARGET" = oneplus6-release ] && NAME=lpl-enchilada-release RELEASE=yes
    ARTIFACTS=("$NAME.boot.img" "$NAME.rootfs.img" "$NAME.packages.txt")
    # NAME is also the IMAGE_ID. ext4 for UFS (4096-byte sectors), like Mobian's build.sh for qcom
    VARS=(-t image:"$NAME" -t firstboot:"$FIRSTBOOT" -t release:"$RELEASE"
          -e MKE2FS_DEVICE_SECTSIZE:4096) ;;
  *) echo "usage: $0 [amd64|arm64|oneplus6|oneplus6-firstboot|oneplus6-release|amd64-release]" >&2; exit 2 ;;
esac
RUNNER=${DEBOS_RUNNER:-auto}
IMAGE=${DEBOS_IMAGE:-godebos/debos@sha256:0083e073f3b2b9b51ba7b72c6acc1611274fec2e033dd3764d98825cc4f074cf}
read -ra EXTRA <<< "${DEBOS_ARGS:-}"

die() { echo "build-image: $*" >&2; exit 1; }

if [ "$RELEASE" = yes ]; then
  # a release image carries nothing of the build machine: no key, no time zone (ADR 0022)
  KEY= TZNAME=${LPL_TIMEZONE:-Etc/UTC}
else
  KEY=$(cat "$HOME/.ssh/id_ed25519.pub" 2>/dev/null || cat "$HOME/.ssh/id_rsa.pub" 2>/dev/null) \
    || die "no SSH public key in ~/.ssh — run: make setup"
  # The image gets the building machine's time zone; nothing personal goes into git.
  TZNAME=${LPL_TIMEZONE:-$(timedatectl show -p Timezone --value 2>/dev/null || true)}
  TZNAME=${TZNAME:-Etc/UTC}
fi
[[ $TZNAME =~ ^[A-Za-z0-9_+/-]+$ ]] || die "odd time zone name: $TZNAME"
[ -r /dev/kvm ] && [ -w /dev/kvm ] \
  || die "/dev/kvm not readable/writable — add yourself to group kvm and log in again"

# Can the host debos work? Known problems found on Ubuntu 22.04, see STATUS.md.
native_ok() {
  command -v debos >/dev/null || { WHY="debos not installed"; return 1; }
  local v k
  v=$(dpkg-query -W -f '${Version}' debos 2>/dev/null || true)
  if [ -n "$v" ] && dpkg --compare-versions "$v" lt 1.1; then
    WHY="host debos $v is too old (need >= 1.1; its fakemachine exits 0 without building)"
    return 1
  fi
  k=/boot/vmlinuz-$(uname -r)
  [ -r "$k" ] || { WHY="$k is not readable; fakemachine boots the host kernel"; return 1; }
}
docker_ok() { command -v docker >/dev/null && docker info >/dev/null 2>&1; }

WHY=
case "$RUNNER" in
  auto)
    if native_ok; then RUNNER=native
    elif docker_ok; then echo "build-image: $WHY — using container $IMAGE"; RUNNER=docker
    else die "$WHY, and docker is not usable — see STATUS.md / make setup"; fi ;;
  native) native_ok || die "$WHY" ;;
  docker) docker_ok || die "docker not usable (installed? in group docker?)" ;;
  *) die "DEBOS_RUNNER must be auto, native or docker" ;;
esac

# Which commit this is. Untracked files count as changes: the overlay takes them too.
VERSION=unknown
if [ -e .git ] && COMMIT=$(git rev-parse HEAD) \
   && CHANGES=$(git status --porcelain --untracked-files=normal); then
  VERSION=$COMMIT${CHANGES:+-dirty}
fi
BUILD=${GITHUB_RUN_ID:-local}
echo "build-image: IMAGE_VERSION=$VERSION BUILD_ID=$BUILD"

mkdir -p "$OUT"
for f in "${ARTIFACTS[@]}"; do rm -f "$OUT/$f"; done   # never mistake stale output for success

# OnePlus 6: our copies of the pinned Mobian packages, for when Mobian has dropped the
# version (ADR 0013); kept in $OUT/pinned/, where the recipe finds them. Only a warning
# here: install-pinned.sh fails the build if neither Mobian nor the copy matches.
if [ "$OUT" = out/oneplus6 ]; then
  bash scripts/fetch-pinned.sh "$OUT/pinned" \
    || echo "build-image: warning: no copy of some pinned package (gh logged in?); the build needs Mobian to still have it" >&2
fi

# Build VM: kernel + sway don't fit comfortably in debos' default 2 CPUs / 2 GB RAM scratch.
ARGS=(--artifactdir="$OUT" --cpus=4 --memory=4096MB --scratchsize=8G
      -t sshkey:"$KEY" -t timezone:"$TZNAME" -t imageversion:"$VERSION" -t buildid:"$BUILD"
      "${VARS[@]}" "${EXTRA[@]}" "$RECIPE")
if [ "$RUNNER" = native ]; then
  debos "${ARGS[@]}" || die "debos failed (rerun with DEBOS_ARGS='-v --show-boot')"
else
  TTY=(); [ -t 0 ] && [ -t 1 ] && TTY=(-it)
  docker run --rm "${TTY[@]}" \
    --device /dev/kvm --group-add "$(stat -c %g /dev/kvm)" \
    --user "$(id -u):$(id -g)" --security-opt label=disable \
    --mount type=bind,source="$PWD",destination=/recipes --workdir /recipes \
    "$IMAGE" "${ARGS[@]}" \
    || die "debos (container) failed (rerun with DEBOS_ARGS='-v --show-boot')"
fi

for f in "${ARTIFACTS[@]}"; do
  [ -s "$OUT/$f" ] || die "debos finished but $OUT/$f is missing — rerun with DEBOS_ARGS='-v --show-boot'"
done
echo "build-image: OK ($RUNNER) — $(cd "$OUT" && ls -sh "${ARTIFACTS[@]}" | tr '\n' ' ')"
