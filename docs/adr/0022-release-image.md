# 0022 — Release image variant for the OnePlus 6: no key, no password, PIN and admin password at first start

- Status: accepted (owner, 2026-11-30: the requirements; amended the same day with the
  owner's decisions on root, SSH keys, PIN length, machine-id and CI, and the builder's
  SSH key proposal accepted as written; mechanisms and text by the builder)
- Date: 2026-11-30
- Extends ADR 0014 (lock after reboot), 0015 (wayvnc dev-only), 0019 (host keys), 0020
  (sudo and root: "release images get no key")

**Context:** every image so far is an own build: it carries the build machine's SSH key
for `phone` and root, the dev PIN `1234`, the build machine's time zone and a machine-id
made at build time (the same on every phone flashed from it). None of that may be in an
image given to anyone else (TASKS "Before publishing any built image"). And without a
key and a root password nobody could ever become root on such a phone.

**Decision:** a third OnePlus 6 variant, `make image-oneplus6-release`
(`out/oneplus6/lpl-enchilada-release.*`), and the same as a VM, `make image-release`
(`out/release/`), to test it. `build-image.sh` passes no SSH key and the time zone
`Etc/UTC` (`LPL_TIMEZONE` overrides). `image/release.sh` runs last in the chroot, changes
the image and then checks it; any check failing fails the build:

| What | How |
|---|---|
| No SSH key, `phone`'s or root's | none passed; the build fails if an `authorized_keys` exists. sshd reads keys only from root's `/etc/ssh/authorized_keys/%u` (empty): nobody logs in until the owner adds a key (below) |
| No root password, no PIN | root locked as in every image (ADR 0020); `phone`'s password locked (`!`); both set at the first start |
| `lock_on_start=yes`, no wayvnc | set / not installed (ADR 0015); checked |
| No passwordless `sudo` beyond the allowlist | `visudo -c`, no `NOPASSWD: ALL`, no sudoers file but `50-lpl` |
| No SSH host keys | as in every image (ADR 0019); checked |

**machine-id on the first boot, in every image** (also own builds, owner 2026-11-30):
`image/first-boot-id.sh` runs last in every target recipe: `/etc/machine-id` empty,
`/var/lib/dbus/machine-id` removed; systemd makes and keeps one on the first boot
(machine-id(5)). That makes the first boot a systemd "first boot", with two side effects,
both turned off:
- `systemd-firstboot.service` (in Debian's `systemd`) would ask for locale, keymap, time
  zone and root password **on the console** and wait there: masked.
- systemd enables units by preset on a first boot (Debian ships `90-systemd.preset`:
  e.g. `systemd-networkd-wait-online`, `systemd-homed`, `systemd-sysext`):
  `/etc/systemd/system-preset/00-lpl.preset` = `disable *`, so the image's own enabled
  units are what runs.

**First start** (all images have the code; only a release image has the markers, root's
files in `/var/lib/lpl`):
1. **PIN** (`first-start`): the session starts locked whatever `lock_on_start` says. The
   lock screen asks "Choose a PIN (6 to 12 digits)" (owner: at least 6), then again; not
   digits, too short or long, or two different entries: it says so and starts over. No
   wrong-PIN delay in this mode. Then it unlocks.
2. **Admin password** (`first-start-admin`; owner: required, a terminal step, not a
   keyboard inside the lock screen): the main terminal runs `phonectl setup` instead of
   tmux and shows the on-screen keyboard. It asks twice for the admin (root) password:
   at least 8 characters, not the PIN. Then the same terminal becomes the normal tmux
   session. Until then `phonectl` refuses everything that opens a shell, an app or the
   browser (`win`, `app` and the launcher, `browser`, the quick settings panel, `vnc`,
   `ssh`; `SETUP_VERBS` in phonectl lists what works), Ctrl-C / Ctrl-Z are ignored, and
   foot's "new terminal" key is off. A closed terminal comes back as the setup. This is
   to make sure the owner sets it, not a security boundary: who can skip it is the
   owner, who loses only root.
- Both are set by `/usr/share/lpl/first-start.py pin|admin` (secret on stdin), run as
  root through **one more passwordless sudo rule** in `50-lpl` (all images, exactly these
  two argument lists). It works only while its marker exists (admin: only after the
  PIN), checks the secret (the admin password against the PIN's hash, with libcrypt),
  sets it with `chpasswd`, removes the marker and logs `lpl-first-start`. Afterwards it
  refuses (exit 3). Nothing else of `phone` runs before the first start on a release
  phone.

**Wi-Fi without root** (owner, all images): `phonectl wifi connect` to a new protected
network registers its own iwd agent over D-Bus (Gio from python3-gi, already in every
image), calls `Network.Connect`, and answers iwd's passphrase request (only iwd's, only
for that network). iwd saves the network itself once connected. No `sudo`, no file
written by us; a wrong passphrase leaves nothing behind.

**SSH keys for `phone`** (builder's proposal, accepted by the owner as written):
- **Where keys live:** root's `/etc/ssh/authorized_keys/phone` (0644). Release images
  read only that file (`sshd_config.d/00-lpl-release.conf`), so a process running as
  `phone` (an agent, ADR 0020) can't add a key by itself; adding one takes the admin
  password. Root gets no key (no root login over SSH). Own builds read that file and
  `~/.ssh/authorized_keys` (the laptop's `make sync` needs root's key).
- **`phonectl ssh import gh:USER`** (also `lp:USER`): fetches
  `https://github.com/USER.keys` over HTTPS with Python's stdlib (no `ssh-import-id`),
  shows each key's type, fingerprint and comment, asks `[y/N]` (`--yes` skips that),
  then installs them with `sudo` (admin password). `phonectl ssh keys [--json]` lists,
  `phonectl ssh remove FINGERPRINT` removes (admin password).
- **`phonectl ssh pair`**: for a laptop without a published key. Asks for the admin
  password, then listens on 10.66.0.1:2223, **bound to the USB interface** (a packet
  for that address arriving over Wi-Fi doesn't reach it), for at most **10 minutes** and
  **one** key. The laptop sends its public key (`make pair`, `scripts/ssh-pair.sh`) and
  prints its fingerprint; the phone shows the same one and asks `[y/N]`. Then it stops;
  on timeout, refusal or Ctrl-C too. Nothing stays running, no password login is ever
  switched on.
- The root side is `/usr/share/lpl/ssh-keys.py`, which checks every key itself
  (types: ed25519, ECDSA, the two FIDO types, RSA ≥ 2048 bits; no options).
  All of `ssh` refuses while the screen is locked; changes log to the journal (`lpl-ssh`).

**CI** (owner): the weekly `arm64.yml` run builds and checks the release image instead
of the locked one; manual runs also build the first-boot image.

**Tested:** `make test-release` boots a copy of the release VM without SSH: QMP screen
dumps (`tests/ppm.py` finds the PIN pad), keys typed through the VM keyboard, and the disk
read with `debugfs` before and after (PIN and admin password hashes, markers,
machine-id, host keys, enabled units, journal lines); then a second boot with the normal
PIN pad. `make test` runs both first-start steps on the dev VM without a reboot (with the
gate), the helper refusing there, the no-root Wi-Fi connect (hwsim), and `ssh import`,
`remove` and `pair` (a veth pair as the USB link, the laptop script inside a network
namespace).

**Consequences:**
- Own builds keep their key, `1234` and the build machine's zone; their machine-id is
  now made on the first boot too, so a reflash changes the USB gadget's MAC addresses
  and DHCP ids.
- The release phone's owner gets root with the admin password, Wi-Fi without it, and
  remote login only after adding a key on the phone.
- `release.sh` is the one list of what a release image must not contain; a new secret
  or dev-only thing must be added there.

**Hardening sysctls, all images** (release prep, 2026-12-06, session 48; from the app
sandbox proposal's release-prep item): `/etc/sysctl.d/90-lpl-hardening.conf`
- `dev.tty.legacy_tiocsti = 0`: no process can push keystrokes into a terminal it has
  open (TIOCSTI). Nothing of ours uses it: tmux and foot write to the pty master, wvkbd
  types through Wayland's virtual keyboard, `lock.py` and `phonectl` don't (grepped).
- `kernel.yama.ptrace_scope = 1` (builder's choice of 1 over 2): ptrace only on one's own
  descendants. As `phone`, `strace CMD` and `gdb ./prog` work; `gdb -p` / `strace -p` of a
  running process (and reading its memory) need root, so an agent running as `phone`
  can't attach to the lock screen, the terminal or the browser. Root's gdb / strace work
  under both (CAP_SYS_PTRACE). 2 would also stop `phone` from tracing its own children (an
  agent debugging its own program would need the admin password) for little gain: a
  process that can start children can already do anything they could. Nothing of ours
  attaches: `phonectl debug snapshot` reads `/proc/PID/status`, `fd`, `cmdline` (read
  access, which Yama doesn't gate) and `stack` as root only.
- Both are already the defaults of both kernels we ship (Debian 6.12: `LEGACY_TIOCSTI`
  off, Yama built in; Mobian 6.18-sdm845: the same; the phone reads 0 and 1 today). The
  file makes them explicit, so a kernel built differently can't loosen them; without a
  `-` prefix, so a kernel without Yama shows as a failed `systemd-sysctl`.
- Checked: `make test` / `test-arm64` run `tests/hardening.py` as `phone` (TIOCSTI refused
  with EIO, attach to a non-descendant refused, to its own child allowed);
  `check-oneplus6` and `test-release` check the file in the image.

**CI release assets** (owner's Must, 2026-12-06, session 48): manual `arm64.yml` runs
attach the checked release image to a pre-release `oneplus6-release-<commit7>-run<run id>`
(`scripts/release-assets.sh`: `boot.img`, the rootfs as zstd, split over 2 GiB, the
package list, `SHA256SUMS`, `SHA256SUMS.img`); the runbook flashes only those. Not the
first-boot image: CI's has a throwaway key nobody holds and the dev PIN. The job's token
can write contents; the image builds don't get it.

**On a phone** (2026-12-06, session 48; `17e5eea` from those assets, runbook "Real-phone
log"): the first start as written: PIN, admin password, Wi-Fi without root, `ssh import`
and `ssh pair` over real USB; nothing of the build machine on it (its key refused, no
`authorized_keys`, `1234` not a password, no wayvnc / netconsole). Notes:
- **Root over SSH on a dev phone** (the laptop's `make sync`, tests): the owner puts the
  laptop's key into `/etc/ssh/authorized_keys/root` with `sudo` (runbook). That is the
  owner's own act with the admin password; no `phonectl` verb for it, so a release phone
  keeps "root gets no key" unless its owner does this.
- **Clock at the first start (found):** the image starts with systemd's built-in clock
  floor (April 2026) until time sync, which came 41 s after Wi-Fi here. HTTPS in that
  window fails on certificates newer than the floor (GitHub's: 2026-10-30): the first
  `ssh import gh:` failed, the second worked. The first-start journal lines are dated
  April. Fix proposed in TASKS (the image's build time as the floor).

**First-start fixes** (owner's task, 2026-12-06, session 49; ADR 0019 notes):
- **3. Time zone** (optional, after the admin password, same terminal): "Time zone
  [UTC]:", an IANA name or a city; Enter keeps UTC. Ctrl-C stays ignored; a wrong name
  is asked again. `make test` (a wrong name, then Enter keeps it) and `make test-release`
  (a wrong name, then `America/New_York`, on the disk).
- **Clock:** `/usr/lib/clock-epoch` (build time) in every image, so the first start's
  HTTPS (`ssh import gh:`) works before time sync. `make test-release` boots the first
  time with the RTC at 2020 and no internet (`run-vm.sh --no-clock`): the first boot's
  files are dated at the build, the journal says the clock was advanced to it.
  `check-oneplus6` checks the file.

**On a phone, the first public release** (2026-12-07, `cabebfa` from CI's release
assets, runbook "Real-phone log"): the clock started at `/usr/lib/clock-epoch` (the
build time) on both boots, before any time sync; the time-zone step came after the admin
password (the owner kept UTC with Enter, then `phonectl timezone` without the admin
password); PIN, admin password, Wi-Fi without root, `ssh import` and `ssh pair` over USB
as before; nothing of a build machine on it.
