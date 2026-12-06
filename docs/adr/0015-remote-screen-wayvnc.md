# 0015 — Remote screen: wayvnc, localhost only; in dev images, optional on user images

- Status: accepted (2026-11-25)
- Date: 2026-11-25 (sessions 14–15)

**Context:** demos, phone debugging without looking at the phone, and dock-mode testing
(ADR 0005 lists "wayvnc in the image") need a view of the screen from another machine.
`phonectl screenshot` gives still images only. The phone is reached over SSH with keys
(USB networking or Wi-Fi); VNC's own password authentication is weak and a VNC port on
the network would be a second way in next to SSH.

**Decision (owner, session 14):**
- **wayvnc in dev images; optional on user images** (owner, session 15). Dev images =
  the VMs (amd64, arm64) and the OnePlus 6 first-boot image: Debian `wayvnc` installed
  (`rootfs.yaml` variable `vnc: yes`, the default). User images = the normal (locked)
  OnePlus 6 image: not installed (`vnc: no`); whoever wants it runs
  `sudo apt install wayvnc` (`/usr/share/lpl/wayvnc.config` is in every image).
  `phonectl vnc on` says so when it's missing; `vnc status --json` has `installed`.
- **Off by default** everywhere: nothing starts it; `phonectl vnc on [OUTPUT] | off |
  status [--json]` does.
- **Localhost only:** wayvnc binds to `127.0.0.1:5900` (`/usr/share/lpl/wayvnc.config`,
  passed with `--config` so `~/.config/wayvnc` can't change it; address and port are
  also on the command line). No VNC password: the way in is SSH port forwarding,
  `ssh -L 5900:localhost:5900 phone@PHONE`, so SSH's key login is the authentication.
  No password-only VNC on a network address.
- **Output:** the built-in screen by default (`internal_output` logic of `phonectl
  display`); `phonectl vnc on NAME` captures another output (dock-mode testing) by
  restarting wayvnc on it.
- Input from the viewer stays on (wayvnc's virtual keyboard/pointer), useful for
  debugging.
- **Locking stops VNC** (owner, session 15): `phonectl lock` stops wayvnc before the
  PIN pad comes up, and `phonectl vnc on` refuses while locked, unless
  `/etc/lpl/device.conf` has `vnc_while_locked=yes` (default `no`; the dev VM keeps `no`,
  the smoke test sets `yes` only for its own check). After unlocking, VNC stays off
  until `phonectl vnc on` again. Every lock goes through `phonectl lock` (also
  `--on-start`), so this covers them all.
- **Tested (session 15):** with `vnc_while_locked=yes`, VNC key input while locked
  reaches only the PIN pad, never the session behind it (details in ADR 0012). Smoke
  checks: lock stops VNC + `vnc on` refused while locked; control (unlocked: typing
  reaches the terminal); locked: marker absent from the terminal; PIN over VNC unlocks.

**Consequences:**
- **Size — why not on user images:** `libneatvnc0` hard-depends on the ffmpeg libraries
  (H.264 encoding): wayvnc brings **88 packages, ~151 MiB installed** (measured on the
  OnePlus 6 image, session 14: 383 → 471 packages, rootfs 1.58 → 1.74 GiB on disk;
  largest: `libflite1` 26 MiB, `libcodec2` 16, `libavcodec61` 13, `libavfilter10` 12,
  `libx265` 9). Too much for a feature most users never turn on; fine for dev images.
  `check-oneplus6` fails if the locked image contains `wayvnc` or `libneatvnc*`, or the
  first-boot image lacks `wayvnc`. If neatvnc's ffmpeg use ever becomes optional in
  Debian, revisit.
- Any local process on the phone can connect to `127.0.0.1:5900` while it's on (single
  user device; `phonectl vnc off` when done).
- Checked by `make test` (on → listening on 127.0.0.1 only → RFB answers → off) and
  `check-oneplus6` (package + config).
