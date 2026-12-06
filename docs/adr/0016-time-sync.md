# 0016 — Time sync: systemd-timesyncd in all images

- Status: accepted (owner, 2026-11-28)
- Date: 2026-11-28 (session 18)

**Context:** on the first successful boot of the OnePlus 6 the clock showed April 2026
(real date: November 2026), the RTC said 1970, and the image had nothing that sets the
time. A wrong clock can break TLS certificate checks and apt's signature dates. The dev
VM gets its time from QEMU's emulated RTC, so tests didn't show it.

**Decision:** Debian's `systemd-timesyncd` in `rootfs.yaml` (all images), enabled. Part
of systemd (ADR 0004 stack: networkd, resolved), SNTP client only, small. Server list:
Debian's defaults (NTP servers from DHCP via networkd where given, otherwise the Debian
pool). No `chrony`/`ntpsec`: no server role or high precision needed.

**Consequences:**
- The phone talks to NTP servers whenever it has a network.
- Offline, the clock is wrong after boot as far as the hardware makes it; timesyncd
  only keeps it from going backwards past its last saved time.
- Checked by `make test`, `make test-arm64` (enabled + running) and `check-oneplus6`
  (package + enabled). Actually reaching a server isn't tested.
