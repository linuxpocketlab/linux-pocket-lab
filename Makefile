# SPDX-License-Identifier: GPL-3.0-or-later
# Linux Pocket Lab — all entry points. Run `make help`.
OUT     := out
SSHOPTS := -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
SSH     := ssh $(SSHOPTS) phone@127.0.0.1
ARGS    ?=
# System changes go in as root over SSH (the injected key, ADR 0020).
ROOTSSH := ssh $(SSHOPTS) root@127.0.0.1
# make sync: TARGET=vm (the dev VM) or phone. A phone over USB is 10.66.0.1; over Wi-Fi
# set PHONE=root@ADDRESS. PHONE_SSHOPTS: e.g. -o UserKnownHostsFile=out/known_hosts_618
TARGET        ?= vm
PHONE         ?= root@10.66.0.1
PHONE_SSHOPTS ?=

.PHONY: help init setup image image-arm64 image-release image-oneplus6 image-oneplus6-firstboot image-oneplus6-release check-oneplus6 netconsole test-release pair vm vm-small vm-arm64 stop ssh sync rollback sync-local rollback-local test test-arm64 clean

help:
	@echo "make init      chmod scripts, git init + first commit (once)"
	@echo "make setup     install host tools on Debian (once)"
	@echo "make image     build the VM image into $(OUT)/ (DEBOS_ARGS=-v for details)"
	@echo "make vm        boot the VM (1080x2280); extra flags via ARGS=--touch"
	@echo "make vm-small  boot the VM at 540x1140"
	@echo "make stop      stop running VMs (by PID file, see scripts/stop-vm.sh)"
	@echo "make ssh       ssh into the running VM"
	@echo "make sync      copy image/overlay/ into the running VM and reload"
	@echo "make sync TARGET=phone      the same onto the phone, with backup (PHONE=, DRY_RUN=1)"
	@echo "make rollback TARGET=phone  undo the last sync onto the phone"
	@echo "make sync-local      on a phone with a checkout: apply image/overlay/ (with backup)"
	@echo "make rollback-local  undo the last sync-local; DRY_RUN=1 make sync-local lists only"
	@echo "make test      headless boot + smoke checks + screenshot"
	@echo "make image-arm64  build the arm64 image into $(OUT)/arm64/ (slow: emulated)"
	@echo "make vm-arm64     boot it in qemu-system-aarch64 (TCG, slow); ARGS=--headless"
	@echo "make test-arm64   headless arm64 boot + basic checks (not part of make test)"
	@echo "make image-oneplus6  OnePlus 6 boot + rootfs images into $(OUT)/oneplus6/ (not flashed)"
	@echo "make image-oneplus6-firstboot  same, starts unlocked (lock_on_start=no)"
	@echo "make image-oneplus6-release    same, release variant: no key, PIN at first start (ADR 0022)"
	@echo "make image-release  release variant as a VM into $(OUT)/release/ (no key, no SSH login)"
	@echo "make test-release   boot a copy of it, do the first start through the VM's keyboard"
	@echo "make pair      send this laptop's SSH key to a phone in pairing mode (USB; KEY=file.pub)"
	@echo "make check-oneplus6  check the OnePlus 6 artifacts (kernel, DTB, boot.img header, rootfs)"
	@echo "make netconsole      receive a dev phone's kernel log over USB into $(OUT)/netconsole/ (Ctrl+C ends)"
	@echo "make clean     remove $(OUT)/"

init:
	chmod +x scripts/*.sh tests/*.sh image/overlay/usr/local/bin/phonectl image/overlay/usr/share/lpl/*.sh image/overlay/usr/share/lpl/*.py
	[ -d .git ] || git init -b main
	git add -A
	git commit -m "Initial skeleton from the brainstorm"

setup:
	bash scripts/host-setup.sh

image:
	bash scripts/build-image.sh

image-arm64:
	bash scripts/build-image.sh arm64

image-oneplus6:
	bash scripts/build-image.sh oneplus6

image-oneplus6-firstboot:
	bash scripts/build-image.sh oneplus6-firstboot

image-oneplus6-release:
	bash scripts/build-image.sh oneplus6-release

image-release:
	bash scripts/build-image.sh amd64-release

test-release:
	bash tests/release-vm.sh

pair:
	bash scripts/ssh-pair.sh $(KEY)

check-oneplus6:
	python3 tests/check-oneplus6.py $(OUT)/oneplus6

# The phone's side (dev images): as root, /usr/share/lpl/netconsole.sh on
netconsole:
	python3 scripts/netconsole-listen.py --out $(OUT)/netconsole $(ARGS)

vm:
	bash scripts/run-vm.sh $(ARGS)

vm-small:
	bash scripts/run-vm.sh --small $(ARGS)

vm-arm64:
	bash scripts/run-vm.sh --arm64 $(ARGS)

stop:
	bash scripts/stop-vm.sh

ssh:
	$(SSH)

ifeq ($(TARGET),vm)
# --chmod: never copy checkout modes (a 0700 checkout would lock non-root users out of /).
sync:
	rsync -rlptDog --chown=root:root --chmod=u=rwX,go=rX -e "ssh $(SSHOPTS)" image/overlay/ root@127.0.0.1:/
	$(ROOTSSH) 'chmod 0755 /usr/local/bin/phonectl /usr/share/lpl/*.sh /usr/share/lpl/*.py /usr/share/lpl/hooks/*.d/* && chmod 0440 /etc/sudoers.d/50-lpl && visudo -cq'
	$(ROOTSSH) 'if [ -x /usr/sbin/nft ]; then systemctl daemon-reload && systemctl reload-or-restart nftables; else echo "firewall: no nftables in this VM image (make image)"; fi'
	$(SSH) 'systemctl --user try-restart wireplumber; phonectl reload'
rollback:
	$(error rollback is for TARGET=phone; the VM is rebuilt with make image)
else ifeq ($(TARGET),phone)
# A real phone: never its device.conf, host key checked, a backup to roll back to;
# firewall rules on trial, undone unless a new SSH connection confirms (ADR 0024).
sync:
	LPL_SSHOPTS="$(PHONE_SSHOPTS)" bash scripts/sync-overlay.sh apply $(PHONE)
rollback:
	LPL_SSHOPTS="$(PHONE_SSHOPTS)" bash scripts/sync-overlay.sh rollback $(PHONE)
else
sync rollback:
	$(error TARGET must be vm or phone, not '$(TARGET)')
endif

# On the phone, from a checkout (ADR 0020): the same overlay onto the running system,
# with a backup of what it replaces. Refuses to run on anything but Linux Pocket Lab.
sync-local:
	bash scripts/sync-overlay.sh apply local

rollback-local:
	bash scripts/sync-overlay.sh rollback local

test:
	bash tests/pre-push-deny.sh
	bash tests/smoke.sh

test-arm64:
	bash tests/smoke-arm64.sh

clean:
	rm -rf $(OUT)
