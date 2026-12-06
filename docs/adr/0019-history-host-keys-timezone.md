# 0019 — Persistent shell history, SSH host keys made on the first boot, time zone

- Status: accepted (owner, 2026-11-28: what is wanted; mechanism proposed by the builder)
- Date: 2026-11-29 (session 19, UI round 1 group D)

**Context:** on the phone, shell history was lost at a restart, the time was shown in UTC
until set by hand, and the SSH host key seemed to change. Found:
- bash writes its history when a shell exits; a power-off or restart doesn't get there.
- openssh-server's install generates host keys **in the image build**, and Debian's
  `sshd-keygen.service` never runs (`ConditionFirstBoot`: our images have a machine-id).
  So a key stayed across reboots but changed with every build, and every phone flashed
  from one image shared the private keys.
- Images were UTC.

**Decision:**
- **History:** `/usr/share/lpl/bashrc`, sourced from `/etc/skel/.bashrc` (so from the
  `phone` user's): `histappend`, `history -a` before each prompt, `HISTSIZE` 100000,
  `HISTFILESIZE` 200000. Debian's `HISTCONTROL=ignoreboth` stays (a leading space keeps
  a command out of the history).
- **Host keys:** removed at the end of the build; `lpl-ssh-keys.service` runs
  `ssh-keygen -A` before sshd when there is no key, i.e. once, on the first boot. They
  stay across reboots. **A reflash makes new ones** (`ssh-keygen -R <address>` on the
  host). Not done by "uninitialising" the machine-id: that also enables systemd's other
  first-boot behaviour.
- **Time zone:** the image gets the **building machine's** zone (`build-image.sh`;
  `LPL_TIMEZONE=` overrides), so nothing personal is committed; CI builds are UTC.
  `phonectl timezone [NAME]` shows or changes it (sudo `timedatectl`). No `device.conf`
  key (one place only: `/etc/localtime`), no location service.

**Consequences:**
- History may hold anything typed in a shell, readable by the user's account.
- `phonectl timezone NAME` needs `sudo` without a password (since ADR 0020: this one
  command is allowed by name; everything else asks).
- machine-id is still set at build time, the same on every phone flashed from one image
  (TASKS).
- Checked by `make test` (history and host key across a reboot, key generation, zone) and
  `check-oneplus6` (no keys in the image, units, zone, history lines).

**Notes (2026-12-06, session 49):**
- **Time zone at a release phone's first start:** release images start in `Etc/UTC`
  (ADR 0022), and the owner of the first release phone had to know `phonectl timezone`.
  `phonectl setup` now asks, after the admin password: "Time zone [UTC]:", an IANA name,
  any case, or a city alone when only one zone has it (`new york`); a near
  miss lists up to 8 candidates, anything else shows examples; Enter keeps the zone.
  Set through `phonectl timezone` (its existing sudo rule). Still no location service.
- **Clock floor:** every image has an empty `/usr/lib/clock-epoch` made at the build
  (`image/first-boot-id.sh`); systemd moves a clock that is behind its mtime forward to
  it at boot. The OnePlus 6's RTC isn't kept, so the first boot used to start at
  systemd's own build date (April 2026) until time sync, and HTTPS to newer certificates
  failed meanwhile (session 48). Later boots also have timesyncd's saved clock.
