# AGENTS.md — start here

You are working on **Linux Pocket Lab** (short and internal prefix: `lpl`): a minimal,
terminal-first Linux distro for old phones, designed to be built and extended by AI agents.
Always three words, never "PocketLab" (ADR 0025). Home: **`github.com/linuxpocketlab/linux-pocket-lab`**
(public); development happens there. Commits from before the public release (2026-12) are
in the owner's private archive (`light-phone-linux`): commit hashes and "session N" in older
docs point there.

This repo is the project's memory. Everything you need to continue is in git.
Nothing important lives only in a chat.

## Session protocol

1. Read `STATUS.md` (current state, what's broken, next tasks).
2. Skim `docs/CONTEXT.md` once if you're new; check `docs/adr/` before changing a past decision.
3. Pick a task from `STATUS.md` → "Next" or from `TASKS.md`.
4. Work in small steps: edit → `make sync` (VM running) → `make test`.
5. Commit with a clear message (one topic per commit) and push. Every commit: a DCO
   sign-off (`git commit -s`, the human's name), `Co-Authored-By:` for the agent, and
   **no `Claude-Session:` links** (or other links to private chats): drop them if your
   environment adds them.
6. **Before you stop:** update `STATUS.md` (current state, what's broken, next steps; keep
   it about one page: replace, don't append a session log).
   If you made or changed a decision, add or edit an ADR in `docs/adr/`.
   If the architecture changed (a component, a `phonectl` verb, a status), update the
   map: `docs/architecture/HOW-TO-UPDATE.md`.

## Roles & workflow

- **Owner (human):** sets priorities, accepts ADRs, reviews merges.
- **Planning chat (Claude; may read the repo, no shell):** research, decisions, ADR drafts
  and task prompts. It does not edit the repo unless the owner asks; its decisions arrive
  as prompts or ADR text. Its edits are left uncommitted for the builder to review and commit.
  Its handoff (how we work, parked decisions, its starting prompt):
  `docs/notes/planning-handoff.md`.
- **Builder agent (this session type):** the only writer. Code, builds, tests,
  commits and pushes.
- **Agent on the phone** (ADR 0020; its manual is in
  `image/overlay/usr/share/lpl/agents/`): changes the user layer; in an optional local
  clone there it commits on a branch only (no GitHub token, no push). The builder on the
  laptop fetches over SSH, reviews the diff before running anything from it, and merges.
- **One task per session.** Start by reading STATUS.md; end by updating STATUS.md
  (and TASKS.md), then commit and push.
- **ADRs written by agents are "proposed"** until the owner accepts them. Don't build
  big work on a proposed ADR without asking.
- **Commit small, push after each commit**, on a branch: one branch (or worktree) per
  task, ending in a pull request whose description is the session report. `main` must
  always build and pass `make test`.
- **Merging: only on the owner's explicit "merge" for that pull request** (squash merge,
  after the `ci` and `dco` checks are green). Never merge on your own judgement, and an
  OK for one PR is not an OK for the next. Docs-only PRs are cheap: `ci` skips the image
  build and `make test` for them and is green in seconds (`scripts/ci-scope.sh`). Admin
  merges (`--admin`, past the checks) stay for emergencies, on the owner's word, and are
  named in the session report.
- **Only the owner's GitHub no-reply address in commits** (author and committer). Merge
  with it set explicitly: `gh pr merge N --squash --author-email "$(git config lpl.email)"`
  (GitHub makes the merge commit and may otherwise take another address from the
  account); after the merge, check the merge commit's author. Never write any other
  address of the owner into the repo, a commit, a PR or a log. The pre-push hook enforces
  it for pushes (`lpl.email`; CONTRIBUTING, "Maintainers").
- PR descriptions, STATUS and commit messages describe changes, not incidents involving
  the owner's personal data.
- **Ask first** before anything destructive or outside the repo: deleting data, Docker
  volumes/images of other projects, host config changes, new dependencies or services.
- **Decisions made outside the repo** (chat, call) must end up in an ADR or STATUS.md —
  if it's not in git, it didn't happen.

## Repo map

```
AGENTS.md          this file (CLAUDE.md points here)
STATUS.md          current state, about one page — update at the end of every session
TASKS.md           backlog checklist (moves to GitHub Issues when public)
docs/CONTEXT.md    goals, constraints, non-goals (the "why")
docs/VISION.md     where the project is going (README's tagline and "Vision")
docs/adr/          one short file per decision (NNNN-title.md)
docs/architecture/ 3D architecture map (open index.html); check.py, HOW-TO-UPDATE.md
image/             everything that becomes the OS image
  rootfs.yaml      debos sub-recipe: the root filesystem, shared by all targets
  release.sh       last step of a release build (ADR 0022): no key, no password, checks
  amd64-vm.yaml    debos recipe for the development VM
  arm64-qemu.yaml  arm64 build check in QEMU (make image-arm64 / test-arm64)
  devices/<codename>/  per-device recipe + overlay (oneplus-enchilada: boots on the phone;
                       overlay-dev/: dev images only, netconsole; pinned-packages.txt:
                       checksums of our copies of pinned Mobian packages, ADR 0013)
  overlay/         files copied 1:1 onto the root filesystem
    usr/local/bin/phonectl      the control CLI (single control point)
    usr/share/lpl/              session, status/nav bars (bars.py), quick settings (quick.py),
                                keyboard helper, apps/, hooks/
    usr/share/lpl/agents/       manual for agents on the phone (ADR 0020); keep it current
    etc/lpl/device.conf         per-device settings (built-in output)
    etc/lpl/sway/config         compositor config
    etc/tmux.conf, etc/xdg/foot/foot.ini
scripts/           build-image.sh (debos native or container, ADR 0008), host-setup.sh, run-vm.sh,
                   sync-overlay.sh (overlay onto a running system, with backup),
                   fetch-pinned.sh (our copies of pinned Mobian packages, ADR 0013),
                   pre-push-deny.py (maintainers' pre-push hook: no private values, only the
                   no-reply address as author/committer; CONTRIBUTING),
                   ci-scope.sh (ci.yml: is a pull request docs-only?)
tests/smoke.sh     boots the VM headless and runs smoke checks
tests/pre-push-deny.sh  the maintainers' pre-push hook against a throwaway repo (make test, host side)
tests/smoke-arm64.sh  arm64 boot check (make test-arm64; slow, not part of make test)
tests/check-oneplus6.py  checks the OnePlus 6 artifacts without a phone (make check-oneplus6)
tests/release-vm.sh  first start of the release VM, without SSH (make test-release)
tests/firewall.sh  what gets in, from a network namespace (run in the VM by make test)
tests/netconsole.sh  netconsole over a fake USB controller to a listener (run in the VM by make test)
tests/modem.sh     mobile data, SMS, SIM PIN against a virtual / mock modem (fake-modem.py)
tests/vm-hotplug.py  plugs/unplugs the VM's 2nd display (run in the VM, see the file)
Makefile           all entry points (`make help`)
.github/workflows/ ci.yml: image + `make test` on push/PR to main (KVM runner; docs-only PRs:
                   only docs/architecture/check.py); arm64.yml: weekly
                   (arm64 QEMU test + OnePlus 6 release image build/check) + manual (also the
                   first-boot image; start by hand before flashing); dco.yml: sign-off on
                   every PR commit. Fork PRs: no secrets, read-only token (CONTRIBUTING.md)
out/               build artifacts (git-ignored)
```

## Commands

| Command | What it does |
|---|---|
| `make setup` | Install host tools (Debian or Ubuntu; debos natively or via container, ADR 0008) — once |
| `make image` | Build `out/lpl-amd64.img` + kernel/initrd with debos |
| `make vm` | Boot the VM in a window (1080×2280, phone-like) |
| `make vm-small` | Same at 540×1140 (lighter) |
| `make stop` | Stop running VMs by PID file (never `pkill` by name: that also kills debos' build VM) |
| `make ssh` | SSH into the running VM (port 2222, user `phone`; root: `ssh -p 2222 root@127.0.0.1`) |
| `make sync` | Copy `image/overlay/` into the running VM and reload sway |
| `make sync TARGET=phone` / `make rollback TARGET=phone` | Same onto the phone, logging in as root (USB `10.66.0.1`, Wi-Fi `PHONE=root@ADDR`; `PHONE_SSHOPTS=`, `DRY_RUN=1`): never its `device.conf`, backup first, sudoers checked before; changed firewall rules checked with `nft -c`, loaded on trial and undone after 60 s unless a new SSH connection confirms (ADR 0024; skipped without `nft` on the target). No packages, groups or device overlay |
| `make test` | Headless boot + smoke checks + screenshot in `out/screenshots/` |
| `make image-arm64` / `make test-arm64` | arm64 image in `out/arm64/`, booted in emulated QEMU (slow; phase 1 gate) |
| `make image-oneplus6[-firstboot]` / `make check-oneplus6` | OnePlus 6 boot + rootfs images in `out/oneplus6/`, checked without a phone; flashing: `docs/flashing-oneplus6.md` |
| `make netconsole` | Laptop side of a dev phone's netconsole (kernel log over USB, `netconsole.sh on` as root on the phone): writes `out/netconsole/`, Ctrl+C ends; runbook `docs/flashing-oneplus6.md` |
| `make image-oneplus6-release` / `make image-release` + `make test-release` | Release variant (ADR 0022: no SSH key, no password; PIN and admin password chosen at first start), for the OnePlus 6 / as a VM in `out/release/`, whose first start the test does without SSH |
| `make pair` | Send this laptop's SSH key to a phone running `phonectl ssh pair` (USB, ADR 0022) |
| `phonectl vnc on [OUTPUT]` / `off` | Remote screen (wayvnc, off by default, **localhost only**; dev images only — VMs + OnePlus 6 first-boot; user images: `sudo apt install wayvnc`, ADR 0015). Then `ssh -p 2222 -N -L 5900:localhost:5900 phone@localhost` (VM; phone: `ssh -N -L 5900:localhost:5900 phone@10.66.0.1`) and a VNC viewer on `localhost:5900` |
| `make sync-local` / `rollback-local` | On a phone with a checkout (ADR 0020): apply `image/overlay/` with a backup / undo it |
| `make clean` | Remove `out/` |

Fast loop: keep `make vm` running, edit files under `image/overlay/`, run `make sync`.
Rebuild the image only when packages or the recipe change.

## Conventions

- **phonectl is the single control point.** Nav bar, gestures, voice and agents all call
  `phonectl <verb>`. New behaviour = new verb. If something can't be done via phonectl, that's a bug.
- **Machine-readable state:** verbs that report state support `--json`.
- **Lightweight:** shell + Python stdlib only. No new dependency, daemon or framework
  without an ADR. Prefer Debian packages over custom builds.
- **Config locations on the device:** system defaults in `/etc/lpl` and `/usr/share/lpl`;
  user overrides in `~/.config/lpl/` (apps, hooks).
- **Apps** are one TOML manifest each in `usr/share/lpl/apps/` (see existing ones).
- **Hooks** are executables in `usr/share/lpl/hooks/<event>.d/`, run by `phonectl hook <event>`.
- **Hardware-agnostic UI:** no hard-coded resolutions, device paths or output names.
  Per-device differences go into device-specific files (`image/devices/<codename>/`).
- **Dock mode groundwork** (ADR 0005): keep multi-output in mind; pin phone-only UI
  (nav bar, on-screen keyboard) to the built-in output.

## Testing — useful, not heavy

- `make test` must stay fast (a few minutes) and must pass before every push to `main`.
- Add a smoke check when you add a verb or a session component; don't build a framework.
- Look at `out/screenshots/smoke.png` after UI changes.

## Safety

- **Flash only images CI built and checked (release assets, checksums verified); a local build needs the owner's explicit OK each time.** (owner, 2026-12-06; phone runbook
  `docs/flashing-oneplus6.md`, step 0). CI attaches them to `oneplus6-release-…`
  pre-releases (manual `arm64.yml` runs).
- The dev image has user `phone` / password `1234` (also the lock screen PIN; SSH is keys-only). Dev only;
  never ship this to a real phone that leaves your desk: that is the release variant
  (ADR 0022, `make image-oneplus6-release`: no key, the PIN is chosen at first start).
- **No passwordless sudo** (ADR 0020): `sudo` as `phone` asks for **root's** password,
  every time; only `timedatectl set-timezone`, `systemctl suspend|reboot|poweroff`
  (ADR 0021) and two root helpers with fixed arguments (`first-start.py`, ADR 0022;
  `modem.py`, ADR 0023) are allowed without. Images ship with root
  locked; the owner sets its password on the device. The injected SSH key is also
  root's: `ssh root@…` is how the laptop administers (`make sync`, the tests). `phone` is
  not in `input` or `video`. Never add a passwordless rule without an ADR.
- **The dev VM boots unlocked** (`lock_on_start=no` in `/etc/lpl/device.conf`): autologin
  goes straight to the terminal. Device images set `lock_on_start=yes` and start at the
  PIN pad (ADR 0014). Without disk encryption (phase 2) the data on a device is still
  readable by someone who has it.
- Never commit secrets, API keys or personal data. SSH keys are injected at build time.
- Inbound is denied by default (ADR 0024, `/etc/nftables.conf`): a new service that must be
  reachable needs a rule there and a line in the ADR.
- Mobile data and SMS (ADR 0023): `phone` only reads ModemManager; changes go through
  `modem.py`; polkit grants nothing (`/etc/polkit-1/rules.d/00-lpl.rules`), and its
  password helper isn't setuid. An SMS's sender or text never goes into a notification or
  a log; received SMS are kept only in `phone`'s `~/.local/share/lpl/sms/` (0700, out of
  `user export`); the SIM PIN never into a command line. **Never
  `udevadm trigger --subsystem-match=net` on a live phone** (it dropped Wi-Fi).
- Remote access is SSH only (keys). wayvnc (`phonectl vnc`) binds to 127.0.0.1 without a
  VNC password and is reached through `ssh -L`; never bind it to a network address.
- AI-assisted contributions are welcome; a human reviews every change (ADR 0006).
  DCO sign-off (`git commit -s`) is required on every commit (`dco` check).
