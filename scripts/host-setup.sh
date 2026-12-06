#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# One-time host setup on Debian/Ubuntu: image builder, emulators, KVM access, SSH key.
# debos: the distro package if it is >= 1.1 (Debian bookworm/trixie), else the
# upstream container via docker (Ubuntu 22.04 ships an unusable 2020 snapshot). ADR 0008.
set -euo pipefail
DEBOS_IMAGE=${DEBOS_IMAGE:-godebos/debos@sha256:0083e073f3b2b9b51ba7b72c6acc1611274fec2e033dd3764d98825cc4f074cf}

sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  qemu-system-x86 qemu-system-arm qemu-user-static binfmt-support \
  qemu-utils ovmf rsync openssh-client make python3

cand=$(apt-cache policy debos 2>/dev/null | awk '/Candidate:/ {print $2}')
if [ -n "$cand" ] && [ "$cand" != "(none)" ] && dpkg --compare-versions "$cand" ge 1.1; then
  sudo apt-get install -y --no-install-recommends debos
elif command -v docker >/dev/null && docker info >/dev/null 2>&1; then
  echo ">> distro debos is ${cand:-missing} (< 1.1): using container $DEBOS_IMAGE"
  docker pull "$DEBOS_IMAGE"
else
  echo ">> WARNING: distro debos is ${cand:-missing} (< 1.1) and docker is not usable."
  echo ">>          Install docker (and join group docker), then re-run: make setup"
fi

if ! id -nG "$USER" | grep -qw kvm; then
  sudo adduser "$USER" kvm
  echo ">> Added $USER to group kvm: log out and back in once."
fi

if [ ! -f "$HOME/.ssh/id_ed25519.pub" ] && [ ! -f "$HOME/.ssh/id_rsa.pub" ]; then
  ssh-keygen -t ed25519 -N "" -f "$HOME/.ssh/id_ed25519"
fi

[ -r /dev/kvm ] && echo ">> /dev/kvm OK" || echo ">> WARNING: /dev/kvm not accessible yet"
echo ">> Host setup done. Next: make image"
