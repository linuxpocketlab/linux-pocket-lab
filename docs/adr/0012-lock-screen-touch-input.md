# 0012 — Lock screen: PIN entry by touch

- Status: accepted (2026-11-24), option 1
- Date: 2026-11-24

**Context:** `phonectl lock` runs swaylock (Debian trixie 1.8.2). On a phone the PIN or
password must be enterable by touch. Tested in the dev VM (session 7): while swaylock
holds sway's session lock (ext-session-lock-v1), sway shows only the lock surface. wvkbd
(a layer-shell surface) is not shown and taps don't reach it, so nothing can be typed by
touch. swaylock draws no keys of its own. A hardware keyboard works (typed via QEMU:
wrong password stays locked, right one unlocks). Unlock from SSH: `pkill -USR1 swaylock`.
Debian trixie has `gtklock` (GTK3, ext-session-lock), `libgtk-session-lock0` with
GObject bindings (`gir1.2-gtksessionlock-0.1`), and `unl0kr` (framebuffer, for
initramfs disk unlock, not a session locker).

**Options:**
1. **Own small lock client with a PIN pad:** Python + GTK3 + gtk-session-lock (GTK3 is
   already in the image via Firefox; new: `python3-gi`, `gir1.2-gtk-3.0`,
   `gir1.2-gtksessionlock-0.1`). Big touch keys, digits only (plus a keyboard field for
   desk mode). Password check via PAM: needs a binding (`python3-pam`) or a small helper —
   to decide. ~200 lines, ours to maintain and to get right security-wise.
2. **gtklock:** Debian package, CSS-themable, C modules. Its password field is a normal
   GTK entry; a keypad would have to be a gtklock module (C). Check first whether an
   existing module or fork already does this.
3. **Patch swaylock:** draw a keypad on its surface and handle touch. Smallest runtime,
   but a fork of a security-critical C program to maintain.

**Decision:** option 1 (owner, 2026-11-24): our own PIN pad on gtk-session-lock,
started by `phonectl lock`. Conditions:
- **Authentication via PAM only** — no password/PIN store of our own. The PIN is the
  user's login password. Python binding: Debian `python3-pampy` (pure Python, ctypes to
  libpam, `pam.authenticate()`), preferred over `python3-pam` (older C extension with
  the low-level PyPAM API). PAM service file: `/etc/pam.d/lpl-lock`.
- **Fail closed:** if the locker crashes, the session stays locked (ext-session-lock);
  recovery only via SSH / phonectl (`phonectl lock` again starts a new locker).
- **Rate limit:** a growing delay after 3 wrong attempts.
- **Big touch keypad on the built-in output;** other outputs get a blank lock surface.
- **Small:** one Python file (`/usr/share/lpl/lock.py`) + a smoke test.
- Packages: `python3-gi`, `gir1.2-gtk-3.0`, `gir1.2-gtksessionlock-0.1`,
  `libgtk-session-lock0` (the gir package doesn't pull in the library), `python3-pampy`.
- Dev image: the `phone` user's password becomes the numeric PIN `1234` (owner,
  2026-11-24), so the digits-only keypad can unlock it.

**Security follow-ups (owner, 2026-11-24):**
- **Failed attempts persist (pam_faillock):** `/etc/pam.d/lpl-lock` = `@include
  common-auth` wrapped in `pam_faillock.so` (`deny=0`: no PAM lockout of its own,
  `fail_interval=86400`, `dir=/var/lib/lpl/faillock`). The attempt is counted *before*
  common-auth (which ends the stack at `pam_deny` on a wrong PIN, so a counter after it
  never runs; a `substack` variant counted the right PIN too); `authsucc` clears the
  tally after a right one. lock.py reads the tally to compute its delay and countdown, so
  killing and restarting the locker doesn't reset the rate limit; a locker killed during
  the check has already counted the attempt. The tally directory belongs to the user,
  because the locker runs unprivileged (pam_faillock has no setuid helper); only code
  already running as that user can reset it. It is under /var/lib, so it also survives a
  reboot.
- **SSH keys only:** `/etc/ssh/sshd_config.d/lpl.conf` sets `PasswordAuthentication no`
  and `KbdInteractiveAuthentication no`, so the PIN (= login password) can't be guessed
  over the network, where the lock screen's rate limit doesn't apply. The key is
  injected at build time (`make image`).
- **Remote screen (VNC, ADR 0015) — tested 2026-11-25 (session 15):** with the screen
  locked and wayvnc kept running (`vnc_while_locked=yes`), keys typed by a VNC client
  (wayvnc's virtual keyboard, same seat) reach **only the PIN pad**: a marker typed while
  locked never shows up in the terminal behind the lock, and the PIN typed over VNC
  unlocks (so the PIN pad got the input). Control: unlocked, the same typing reaches the
  terminal. Smoke checks in `tests/smoke.sh` (`tests/vnc-type.py`). Keys only; pointer
  input over VNC goes through the same seat, not tested separately. By default
  (`vnc_while_locked=no`) locking stops VNC anyway.

**Consequences:** Touch unlock on the phone with a numeric login password; a hardware
keyboard can still type any password. The lock screen is ours to maintain and review
security-wise (keep it small). Lock on idle and a nav bar/gesture entry come later.
