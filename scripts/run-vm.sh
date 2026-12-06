#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Boot the Linux Pocket Lab dev VM (amd64, KVM, direct kernel boot).
# Phone-shaped: 1080x2280 at output scale 2.5 (OnePlus 6), window zoomed to fit.
#   --headless   no window (used by tests)
#   --small      540x1140 at scale 1.25 (lighter)
#   --touch      add a virtual multitouch device (for gesture tests)
#   --no-clock   RTC at 2020, no internet (no time sync): a phone's first boot; the
#                release test checks the clock floor (/usr/lib/clock-epoch) with it
#   --arm64      boot out/arm64/ (make image-arm64) in qemu-system-aarch64 -M virt;
#                emulated (TCG), so expect minutes to boot. QMP: out/arm64/qmp.sock
#   --dir=DIR    boot DIR/{vmlinuz,initrd.img,lpl-amd64.img} instead of out/ (QMP socket,
#                PID file and serial log there too): the release VM, make test-release
# Sound (amd64): an HDA card to a silent backend (ADR 0026).
# SSH: ssh -p 2222 phone@127.0.0.1   Serial log: out/serial.log
# QMP: out/qmp.sock (tests type into the VM with it: tests/qmp.py)
# PID: out/qemu.pid (out/arm64/qemu.pid) — stop a VM with `make stop`, never by a
#      process-name match (pkill qemu-system-x86 would also kill debos' build VM).
set -euo pipefail
cd "$(dirname "$0")/.."

OUT=out ARCH=amd64 QEMU=qemu-system-x86_64
W=1080 H=2280 SCALE=2.5
DISPLAY_OPT=(-display gtk,zoom-to-fit=on)
EXTRA=()
RTC=() NICOPT= KARGS=
for arg in "$@"; do [ "$arg" = --arm64 ] && OUT=out/arm64 ARCH=arm64 QEMU=qemu-system-aarch64; done
for arg in "$@"; do case "$arg" in --dir=?*) OUT=${arg#--dir=} ;; esac; done

for arg in "$@"; do
  case "$arg" in
    --headless) DISPLAY_OPT=(-display none) ;;
    --small)    W=540 H=1140 SCALE=1.25 ;;
    --touch)
      $QEMU -device help 2>/dev/null | grep -q '"virtio-multitouch-pci"' || {
        echo "--touch needs QEMU >= 8.0 (virtio-multitouch-pci); this host has: $($QEMU --version | head -1)" >&2
        exit 1; }
      EXTRA+=(-device virtio-multitouch-pci) ;;
    # like a phone without a set clock: the RTC says 2020 and nothing reaches the
    # internet (no time sync; SSH in still works): only /usr/lib/clock-epoch sets it
    # (no-kvmclock: with KVM the guest would take the host's time from kvmclock)
    --no-clock) RTC=(-rtc base=2020-01-01T00:00:00) NICOPT=,restrict=on KARGS=" no-kvmclock" ;;
    --arm64|--dir=?*) ;;
    *) echo "usage: $0 [--headless] [--small] [--touch] [--no-clock] [--arm64] [--dir=DIR]" >&2; exit 2 ;;
  esac
done

for f in vmlinuz initrd.img lpl-$ARCH.img; do
  [ -f "$OUT/$f" ] || { echo "missing $OUT/$f — run: make image$([ $ARCH = arm64 ] && echo -arm64)" >&2; exit 1; }
done

# A sound card (amd64): an Intel HDA codec with playback and capture, to a silent
# backend: PipeWire, phonectl volume and the mic-in-use dot have a real ALSA card to
# drive, and the host plays and records nothing (ADR 0026).
SOUND=()
[ $ARCH = amd64 ] && SOUND=(-audiodev none,id=snd0 -device ich9-intel-hda -device hda-duplex,audiodev=snd0)

if [ $ARCH = arm64 ]; then
  # pauth-impdef: cheaper pointer-auth emulation (TCG is much faster with it).
  MACHINE=(-M virt -accel tcg,thread=multi -cpu max,pauth-impdef=on -m 2048 -smp 4)
  CONSOLE=ttyAMA0
else
  MACHINE=(-enable-kvm -cpu host -m 2048 -smp 2)
  CONSOLE=ttyS0
fi

exec $QEMU \
  "${MACHINE[@]}" \
  -kernel "$OUT/vmlinuz" -initrd "$OUT/initrd.img" \
  -append "root=/dev/vda1 rw console=$CONSOLE lpl.scale=$SCALE lpl.mode=${W}x${H}$KARGS" \
  -drive file="$OUT/lpl-$ARCH.img",if=virtio,format=raw \
  -vga none -device virtio-gpu-pci,xres=$W,yres=$H,max_outputs=2 \
  -device virtio-tablet-pci -device virtio-keyboard-pci \
  -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:2222-:22$NICOPT "${RTC[@]}" \
  "${SOUND[@]}" \
  -serial file:"$OUT/serial.log" \
  -qmp unix:"$OUT/qmp.sock",server=on,wait=off \
  -pidfile "$OUT/qemu.pid" \
  "${DISPLAY_OPT[@]}" "${EXTRA[@]}"
