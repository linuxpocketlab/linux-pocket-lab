# 0008 — Run debos from its upstream container when the host debos can't

- Status: accepted (2026-11-23)
- Date: 2026-11-16

**Context:** The dev host turned out to be Ubuntu 22.04, not Debian. Its debos package
(1.0.0+git20201203) is unusable: its fakemachine exits 0 without building anything when
`/etc/ld.so.conf.d` contains a symlink, cannot boot the host's 6.8 kernel (no
`modules.dep` in its initramfs → panic), and Ubuntu makes `/boot/vmlinuz-*` root-only,
which fakemachine needs to read. Fixing that natively means sudo changes to the host
kernel files plus building debos from source.

**Decision:** Keep debos (ADR 0001). `scripts/build-image.sh` uses the host debos when it
is >= 1.1 and the host kernel is readable; otherwise it runs the upstream image
`godebos/debos` with docker (`--device /dev/kvm`), which brings its own debos,
fakemachine and kernel. Select with `DEBOS_RUNNER=auto|native|docker`.

**Consequences:** Builds work on non-Debian hosts with only docker + KVM, without running the build as root.
Note: membership in the `docker` group is effectively root on the host; fine on a personal
dev machine, and a reason to add rootless podman support later.
Adds docker as a host dependency on such hosts and a 1.3 GB image download.
The default `DEBOS_IMAGE` is pinned by digest (the 2026-11-03 build that first built our
image); bump it deliberately. Podman is not supported yet.
Verified 2026-11-16 on Ubuntu 22.04: full image build in ~90 s.
