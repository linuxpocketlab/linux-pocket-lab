# Planning chat handoff

For the **planning chat** (AGENTS.md, "Roles & workflow"): how the owner, the planning
chat and the builder work together, and what is decided but parked. Read together with
AGENTS.md, STATUS.md, TASKS.md, docs/CONTEXT.md and docs/VISION.md; this file holds only
what isn't recorded there. The current state is STATUS.md, not this file. Update it at
the next handoff (replace, don't append).

Moved here from the private development archive on 2026-12-07; private details (the
owner's network, SIM and carrier, backup paths, a personal timeline) stay out of this
repo, in the maintainer's git-ignored `out/`.

## Starting prompt for a new planning chat

> Read AGENTS.md, STATUS.md, TASKS.md, docs/CONTEXT.md, docs/VISION.md and
> docs/notes/planning-handoff.md in ~/src/linux-pocket-lab. You're the planning chat for
> this project.

## How we work

- **Owner:** sets priorities, accepts ADRs (often delegates the choice to the planning
  chat), does the physical phone steps, reviews and merges pull requests.
- **Planning chat (Claude, no shell on the laptop; reads the repo over a connected
  folder):** research, decisions, ADR drafts, task prompts for the builder. Its repo
  edits stay uncommitted for the builder, and it edits only while no builder session is
  running (else they slip into the builder's commit).
- **Builder (Claude Code on the laptop):** the only committer. One task per session, on a
  branch, ending in a pull request whose description is the session report. Parallel work
  only in its own worktree / branch.
- **On-phone agent (Claude Code on the phone, ADR 0020):** on test days an observer that
  writes a log in the user layer (`~/.config/lpl/notes/phone-log.md`); copied off to the
  laptop's git-ignored `out/phone-notes/` (private: it has addresses and times).
- **Loop:** decide → the planning chat writes a prompt → the builder works and opens a PR
  → the owner pastes the report → the planning chat reviews and plans the next step →
  the owner says "merge".

### Owner preferences

- Lean prompts. Every prompt starts with `git pull --ff-only` and reading AGENTS.md +
  STATUS.md.
- A new builder session per task. **Put the model at the top of each prompt** (the owner
  asked to be reminded): Sonnet for well-specified features and docs; Opus for unclear
  bugs, hardware, flashing, security design; Fable only if Opus is stuck.
- Explain unclear evidence simply; phone steps one at a time, with the expected output.
- Phone SSH: USB can drop (TASKS); Wi-Fi with `-o HostKeyAlias=10.66.0.1` and the
  flash's known_hosts file works as the fallback.

### Rules kept in prompts

- Flash only images CI built and checked (a manual `arm64.yml` run, release assets,
  checksums verified); a local build needs the owner's explicit OK each time.
- The builder asks before every flash, reboot, rollback and destructive step on the phone.
- On test days the builder doesn't sync, flash or restart the phone.
- Merging: only on the owner's explicit "merge" for that PR (squash, after `ci` and `dco`
  are green); AGENTS.md.
- Decisions end up in an ADR, STATUS.md or TASKS.md.
- Nothing personal in public files: home Wi-Fi, LAN addresses, carrier / APN, country,
  phone timeline details belong in the maintainer's `out/`. A local pre-push hook checks
  pushes against a private list (CONTRIBUTING, maintainers).

## Releases

Manual `arm64.yml` runs publish the OnePlus 6 release image as a pre-release
`oneplus6-release-<commit7>-run<id>` (early, OnePlus 6 only); our copies of the pinned
Mobian packages are the `pin-…` releases. The runbook (`docs/flashing-oneplus6.md`)
flashes only those.

## Next (agreed order, 2026-12-08)

1. **Daily use of the public release** for a few days; the owner collects remarks.
   Meanwhile a YouTube Music terminal player may be built in the user layer (not part of
   the OS).
2. **App sandbox v1, the `tui-net` profile only, then the first messenger in it**
   ([proposal](../proposals/app-sandbox.md)). Messages arrive at the next wake: nothing
   wakes the phone for incoming data in deep sleep.
3. **A separate user for agents** (an ADR draft first): before agents run unattended
   (TASKS, ADR 0020).
4. **User-layer backup to the user's own repo**: the spec first (planning chat), then a
   builder session (TASKS, "After launch").

Later: the USB / suspend root cause (may be the laptop's side), the headset / jack mic
bugs, the dark screen at power-on, the stuck keyboard pane, CrashDump (netconsole), the
sound card missing after some boots, push-to-talk, gestures, dock mode, disk encryption,
upstream reports (two for Mobian ready, `docs/notes/mobian-kernel-*.md`; the dwc3 USB 2
LPM one and the WCD934x capture-link one still to draft).

Check: the first docs-only pull request shows `ci` green in under a minute
(`scripts/ci-scope.sh`; none yet as of 2026-12-08).

## Parked (decided not now)

- Periodic wake while suspended (RTC alarm) for web-app notifications; decide together
  with the first messenger (Firefox web apps today; **nchat** as the likely terminal
  client; app sandbox proposal).
- Wake on SMS (an SMS doesn't wake the phone; it shows at the next wake).
- `schedutil` governor test (needs an hour awake).
- CrashDump: ramoops catches Linux panics but the CrashDump path wipes it; netconsole to
  the laptop on a dev image is the next tool (TASKS).
- Launcher as a real overlay, dock mode / USB display, voice push-to-talk, alert slider,
  Debian packaging.
- A separate user for agents: **a must before agents run unattended** (TASKS, ADR 0020).
- User-layer backup to the user's own git repo (TASKS, after launch): the planning chat
  writes the spec first.

## On-phone observer (test days)

The prompt itself is private (the maintainer's `out/phone-notes/observer-prompt.md`,
copied to the phone's `~/.config/lpl/notes/`). The gist: observe only (no changes, no
`sudo`, no syncs); privacy (no SMS text or numbers, Wi-Fi names, IPs); small footprint (no
long-held inhibits, few `phonectl` calls, close idle connections); append to the same log
with a current "Findings for developers" table; check suspend counts and drain per
locked period, wake behaviour (Wi-Fi, data, SMS), recent fixes, stability and the owner's
UX remarks; a day summary at the end.
