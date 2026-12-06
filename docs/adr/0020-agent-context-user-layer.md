# 0020 — On-device agent context and user layer

- Status: accepted (owner, 2026-11-29, including the mechanisms under "How"; amended the
  same day: no GitHub token on the phone, private archives, a separate Claude credential,
  and "Sudo and root" below, accepted and implemented)
- Date: 2026-11-29

**Context:** an agent working on the phone (in its terminal or over SSH) needs to know
what the phone is and what it may change. And what the owner or an agent changes on the
phone is lost at the next flash unless it has a place of its own that can be saved and
restored.

**Decision:**
- **Manual:** `/usr/share/lpl/agents/AGENTS.md`, in all images. Entry files for user
  `phone`: `~/AGENTS.md`, and `~/CLAUDE.md` pointing to it.
- **User layer first:** agent changes go to `~/.config/lpl/` first. `sudo` and system-wide
  changes only after asking. Never change the lock screen, SSH or network security
  without being asked.
- **History:** `~/.config/lpl/` is a git repository, created on first start; every change
  by an agent is a commit there with a clear message.
- **Upstream:** changes worth keeping for everyone are written up as proposals for the
  repo. The repo stays the source of truth.
- **Who and when:** the agent runs as `phone`, not root, and by default not while the
  screen is locked.
- **User layer:** everything personal lives in `~/.config/lpl/` (apps, hooks, sway.d,
  `device.conf` overrides, `packages.txt`) and `~/.local/bin/`; nothing user-made goes
  into system paths.
- **Export / import:** `phonectl user export [FILE]` writes one archive with the user layer
  and the list of extra packages (manually installed minus the image's package list);
  `phonectl user import FILE` restores it after a flash, reinstalls the packages and
  reloads. Secrets (Wi-Fi `.psk`, tokens, Claude credentials) are excluded by default.
  **Export archives are private** all the same: the filter can miss things.
- **Optional dev setup** (not installed by default): a local clone of the repo on the
  phone. **Phone agents commit locally only** (the user layer, or the clone on a branch);
  **no GitHub token on the phone.** The laptop fetches from the phone over SSH and merges
  after review. `make sync-local` applies the clone's overlay to the running phone, with
  a backup and a one-command rollback. Images are still built on the laptop / CI.
- **Claude Code** is documented, not installed. Before it is installed on the phone,
  `sudo` for user `phone` requires a password, except a short allowlist of
  non-destructive commands `phonectl` needs. Recommended for it: a dedicated, separately
  revocable credential rather than the owner's personal login (**to be verified**).

**How** (builder, accepted):
- **git in all images:** one new Debian package (`git`, with its `perl` dependencies).
- **Entry files:** `/etc/skel/AGENTS.md` + the symlink `/etc/skel/CLAUDE.md`; created in
  the home at build time (`useradd -m`), and by `phonectl user init` where missing (a
  phone updated by `make sync`). A file already there is never overwritten.
- **`phonectl user init`** runs at every session start (`session.sh`); it only creates
  what is missing.
- **`device.conf` overrides:** `~/.config/lpl/device.conf`, an allow-list of keys:
  `internal_output`, `notch_height`, `statusbar_inset`, `browser_preload`,
  `nav_flash_ms`. `lock_on_start` and `vnc_while_locked` are **not** overridable: an
  imported archive or a script must not weaken the lock.
- **Scripts:** the real file in `~/.config/lpl/bin/` (so it is in git), linked from
  `~/.local/bin/`. `~/.local/bin/` itself is exported but not versioned.
- **Image package list:** `/usr/share/lpl/image-packages.txt`, written by each image
  recipe after its last package step.
- **Secrets:** files with secret-looking names or contents are left out of git
  (`.gitignore`, names only) and of the archive; the git history goes into the archive
  only if it holds none. A filter, not a guarantee. Wi-Fi passphrases (`/var/lib/iwd`)
  and `~/.claude` are outside the user layer anyway.
- **Not enforced:** the agent rules are instructions. An agent running as `phone` can
  technically do whatever `phone` can (what `sudo` then allows: below).
- The manual links to files on the phone, not to this repo (it isn't there).

## Sudo and root (proposed by the builder, accepted by the owner 2026-11-29)

Before: `phone ALL=(ALL) NOPASSWD:ALL` in all images. Now (`/etc/sudoers.d/50-lpl`):

**1. Allowlist** (without a password): one entry. (Since 2026-11-30 also suspend, reboot
and poweroff: [ADR 0021](0021-sudo-power-commands.md).)

| Command | Used by |
|---|---|
| `/usr/bin/timedatectl ^set-timezone [A-Za-z][A-Za-z0-9_+/-]*$` | `phonectl timezone NAME` |

Everything else asks, among it what `phonectl` runs for a new Wi-Fi network (writes and
removes a file as root; network security) and for the packages of `user import`.

**2. Which password: root's** (`Defaults:phone rootpw`), set by the owner on the device,
never in an image or in git. Images ship with root locked: until a password is set, only
the allowlist works as `phone`. Not `phone`'s own password: that is the lock screen PIN,
and any process of `phone` can test guesses with PAM's helper `unix_chkpwd`, without delay
or lockout (59 a second in the VM: 4 digits in minutes). The helper refuses to test
root's. Wrong passwords through `sudo`: 5 in 15 minutes lock it for 10
(`pam_faillock`, `/etc/pam.d/lpl-sudo`).

**3. Every time** (`timestamp_timeout=0`). `user import` does its package steps in one
`sudo` call; `make sync-local` runs as a whole under one.

**4. The laptop administers as root over SSH**, with a key only
(`PermitRootLogin prohibit-password`): `make sync`, `make sync TARGET=phone`, the tests.
**Dev images only**, meaning every image of the owner's own builds, which get the build
machine's key: the VMs and both OnePlus 6 variants (owner: without it the locked image
could never be administered). **Release images get no key** (TASKS "Before publishing").
The same key gave root before, through passwordless `sudo`.

**5. `phone` is not in `input` or `video`:** its processes can't read the touchscreen and
keyboards (before: all 7 on the phone), so can't record a PIN or password. `render`
stays (GPU). sway gets its devices from logind.
- **`lisgd` (gestures) will need a solution of its own** for reading the touchscreen; not
  the `input` group for `phone`.
- **Brightness** (quick settings) goes through logind's `SetBrightness`, as `phonectl
  power` does, not through the `video` group.

**Existing systems** (once, as `make sync` doesn't do it): give root the key and **check
that root can log in**; sync; remove `/etc/sudoers.d/90-lpl-dev`; `gpasswd -d phone
input`, `gpasswd -d phone video`; new session; set root's password.

**What this does not stop:** a process running as `phone` can change that user's shell
files to catch a password typed on the phone, and controls Wi-Fi through iwd's D-Bus
policy (group `sudo`) without `sudo`. Safest: type root's password from the laptop only.
**A separate user account for agents** (future ADR) is needed **before agents run
unattended**.

**Consequences:**
- A reflash costs an export before and an import after; Wi-Fi, logins, tokens and root's
  password are set up again by hand.
- The user at the phone needs root's password for system changes (typing it on the
  on-screen keyboard is possible; from the laptop is better).
- The agent rules are still instructions: what backs rule 3 is the password, within the
  limits above.
- The nav bar's buttons are fixed in a system file: changing them stays a repo change.
