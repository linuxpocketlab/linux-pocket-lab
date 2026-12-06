# 0014 — Lock after reboot

- Status: accepted (owner, 2026-11-24)
- Date: 2026-11-24 (nav bar: session 11)

**Context:** tty1 autologin (getty `--autologin phone`) starts the graphical session
without a password. The lock screen (ADR 0012) only protected a running session: after
a reboot — or when sway exits and getty starts a new session — the phone came up
unlocked. A phone that is lost or taken can be rebooted by anyone.

**Decision:**
- **Device images start locked:** autologin → the PIN pad before anything else. Switch
  in `/etc/lpl/device.conf`: `lock_on_start=yes` (device overlays, e.g.
  `image/devices/oneplus-enchilada/`); default `no`.
- **Dev VM stays unlocked by default** (`lock_on_start=no`), stated in AGENTS.md (Safety).
- **How:** sway's `$term` is `phonectl lock --on-start && foot … tmux`. `--on-start` locks
  once per sway instance (marker per sway IPC socket in `$XDG_RUNTIME_DIR`, serialized
  with a file lock) and returns only when the lock holds; if locking fails, the main
  terminal doesn't start (fail closed; recovery via SSH). A sway restart (crash, new
  autologin) locks again. With `lock_on_start=no` it returns at once.
- **Nav bar waits for the lock too** (owner, session 11). Since ADR 0017 (session 19):
  `phonectl bar run` starts the bars only once the marker of `lock --on-start` exists, so
  before the lock there is no bar, and if locking fails none appears (fail closed, like
  the terminal). (Before: swaybar in `invisible` mode until the lock held.)
- **Later (phase 2), note only:** full-disk encryption with a touch passphrase at boot
  (`unl0kr` in the initramfs, as Mobian does). Not built now.

**Consequences:**
- Before the lock nothing tappable exists: no bars, no terminal, the
  on-screen keyboard starts hidden (`wvkbd --hidden`), lisgd isn't started, and mako
  shows a surface only for a notification (nothing sends one at session start).
  Left: sway's key bindings react in that ~1 s with a *hardware* keyboard (`$mod+Return`
  waits for the lock, same `$term`; `$mod+k` could show the on-screen keyboard, which the
  lock then covers).
- Recovery when locking fails: SSH in, fix the locker, then `phonectl lock --on-start`
  (shows the bar and lets `$mod+Return` start the terminal) or reboot.
- Without disk encryption, someone with the phone can still read the storage
  (fastboot boot of another image, or removing it): the lock protects the running
  system, not the data at rest — that's what the phase 2 encryption is for.
- `make test` checks it: `lock_on_start=yes`, reboot the VM → no bars until
  the lock holds, PIN pad, terminal only after the lock, PIN 1234 (typed via QMP)
  unlocks; then a new session whose locker can't lock (bind mount over `lock.py`) → no
  terminal, no bars.
