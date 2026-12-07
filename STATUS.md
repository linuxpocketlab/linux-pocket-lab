# STATUS

_Current state in about one page. Update it at the end of every session (AGENTS.md):
replace what changed, don't append a log. Commits from before the public release are in
the private development archive; "session N" and commit hashes in older docs point there._

## Now (2026-12-07)

- **One device:** the OnePlus 6 (`enchilada`). The maintainer's phone runs the first
  public release, **`cabebfa`**, since 2026-12-07: flashed from its release assets
  (checksums and `check-oneplus6` checked) and started the way a newcomer would, from the
  README and the runbook, which were fixed where they fell short (runbook log). Kernel: Mobian's `linux-image-6.18-sdm845` 6.18.65-1, pinned
  (ADR 0013); our copies of the pinned packages (`.deb` + source) are the `pin-…` releases.
- **Images:** manual `arm64.yml` runs build and check the release image (no key, no
  password; PIN, admin password and time zone at the first start, ADR 0022) and publish
  it as a pre-release `oneplus6-release-<commit>-run<id>` with `SHA256SUMS`; current:
  `oneplus6-release-905125d-run47894720338`. The first public one (`cabebfa`, the phone's,
  the saved known-good set) wasn't carried over to the re-created repo; its files are kept.
- **Which image:** images built from now on say it: `IMAGE_ID`, `IMAGE_VERSION` (commit,
  `-dirty`) and `BUILD_ID` (CI run, else `local`) in os-release, `image` in
  `phonectl status --json`. The phone's `cabebfa` doesn't yet: the next flash brings it.
- **Tests:** `make test` 312/312 (dev VM), `make test-release` 27/27 (the release VM's
  first start, without SSH), `make test-arm64` 12/12; CI runs `make test` on every pull
  request.

## What works (on the phone)

- Terminal session (foot + tmux on sway), status bar, nav bar, on-screen keyboard,
  launcher, quick settings, Firefox ESR overlay, notifications.
- PIN lock (lock on start, Power button, timeout), suspend when locked on battery
  (about 25–31 mA, one-press wake), `phonectl battery`.
- Wi-Fi (iwd, no root needed to connect), USB network to a laptop, SSH with keys only,
  firewall with inbound denied (ADR 0024).
- Mobile data (LTE, IPv4 + IPv6, on demand, reconnects after a network detach), receive-only
  SMS kept on the phone (ADR 0023). SIM PIN unlock: tested against a mock modem only.
- Sound through PipeWire: speaker, built-in mics, headphones, volume keys (ADR 0026).
- Agent-ready: `~/AGENTS.md` and the manual in `/usr/share/lpl/agents/`, the user layer in
  `~/.config/lpl/`, `phonectl user export|import` across a reflash (ADR 0020).
- First start of a release image: the clock at the build time before time sync, PIN,
  admin password, time zone, `ssh import` / `pair` (ADR 0022).

Not yet: voice calls (never, ADR 0004), disk encryption, screen rotation, CJK fonts in
the browser, a separate user account for agents.

## Known issues

One line each in the README ("Known issues") and in [TASKS.md](TASKS.md) ("Known issues
at launch"), with what is known about each further up in TASKS.

New (2026-12-07): after a USB drop the phone's USB controller refused every suspend until
a restart (TASKS, "USB stuck after a drop"). A suspend that keeps failing is now reported
("Phone can't sleep", `suspend_failing` in `phonectl power status`; ADR 0018 note), not
repaired; VM-tested, not on the phone yet. Cause and recovery are open.

## Workflow

Incident (2026-12-07): GitHub's squash merges of PRs #1–#5 took another address of the owner's account as author; the repo was re-created with those five commits' author corrected (same trees).
Prevention: merges set the no-reply address explicitly (`--author-email`), and the pre-push hook refuses any other author or committer address (AGENTS.md, CONTRIBUTING).

One branch and pull request per task; the PR description is the session report; merged
(squash) only on the owner's "merge" (AGENTS.md). Maintainers install the pre-push hook
that keeps private values out (CONTRIBUTING). Planning chat: `docs/notes/planning-handoff.md`.

## Next

In the agreed order (2026-12-07, [planning handoff](docs/notes/planning-handoff.md)):

1. Daily use of the public release (`cabebfa`) for a few days; the owner collects remarks.
2. A separate user account for agents on the phone, with an ADR first, before agents run
   unattended (ADR 0020; no SMS access, no `su`).
3. User-layer backup to the user's own repo: the planning chat writes the spec, then a
   builder session (TASKS, "After launch").
4. The first messenger together with app sandbox v1
   ([proposal](docs/proposals/app-sandbox.md)).

Later (TASKS): the two microphone bugs with something in the headphone jack; the CrashDump
resets, tracked with netconsole on a development image; push-to-talk; dock mode; the USB
drop's cause and recovery; `schedutil`, wake on SMS, rotation, CJK fonts; the backlog to
GitHub Issues as people start using them.
