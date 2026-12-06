#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Android boot image for the OnePlus 6 — runs in the chroot after filesystem-deploy
# (so / is the image and has its final UUID).   bootimg.sh OUTPUT
# Adapted from Mobian (mobian-recipes, branch mobian-trixie, GPL-3.0):
# devices/qcom/bootloader.sh + configs/sdm845.toml. Same layout and offsets: header v0,
# page size 4096, kernel = gzip'd Image with the DTB appended (the bootloader has no
# separate DTB slot in v0), ramdisk = Debian's initrd, mkbootimg's default base
# 0x10000000 + Mobian's offsets.
# The mobile.* arguments matter after the build too: qcom-phone-utils' initramfs scripts
# read mobile.root (Android bootloaders append their own root=), and its kernel hook
# (/etc/kernel/postinst.d/zz-qcom-bootimg) rebuilds the image on the phone from them
# when the kernel package is upgraded.
set -eu
OUT=${1:?usage: bootimg.sh OUTPUT}
SOC=qcom/sdm845 VENDOR=oneplus MODEL=enchilada

ROOT_UUID=$(findmnt -n -o UUID /)
[ -n "$ROOT_UUID" ] || { echo "bootimg: / has no UUID (run after filesystem-deploy)" >&2; exit 1; }
KVER=$(linux-version list | tail -1)
[ -n "$KVER" ] || { echo "bootimg: no kernel installed" >&2; exit 1; }
DTB=/usr/lib/linux-image-$KVER/$SOC-$VENDOR-$MODEL.dtb
for f in "/boot/vmlinuz-$KVER" "/boot/initrd.img-$KVER" "$DTB"; do
  [ -s "$f" ] || { echo "bootimg: $f missing" >&2; exit 1; }
done
# Our DTB properties (USB 2 LPM off). The kernel hook zy-lpl-dtb added them when the
# kernel was installed; here a missing one fails the build. Patched in place, so the
# rootfs and boot.img keep the same DTB (zz-qcom-bootimg on the phone reads that file).
python3 /usr/share/lpl/dtb-quirks.py "$DTB"

# console=tty0 last: /dev/console is the screen, so a boot that hangs shows why (Mobian
# has only the serial console, which needs the phone opened). loglevel=7: verbose while
# we bring the phone up. The output scale is device.conf's scale= (no lpl.scale here).
CMDLINE="mobile.root=UUID=$ROOT_UUID mobile.qcomsoc=$SOC mobile.vendor=$VENDOR mobile.model=$MODEL"
CMDLINE="$CMDLINE console=ttyMSM0,115200 console=tty0 init=/sbin/init ro loglevel=7"

TMP=$(mktemp -d)
cat "/boot/vmlinuz-$KVER" "$DTB" > "$TMP/kernel-dtb"
mkbootimg -o "$OUT" \
  --kernel "$TMP/kernel-dtb" --ramdisk "/boot/initrd.img-$KVER" \
  --pagesize 4096 --kernel_offset 0x8000 --ramdisk_offset 0x1000000 \
  --second_offset 0x0 --tags_offset 0x100 \
  --cmdline "$CMDLINE"
rm -rf "$TMP"
echo "bootimg: $OUT — kernel $KVER, $(basename "$DTB"), cmdline: $CMDLINE"
