# STATUS

_Current state in about one page. Update it at the end of every session (AGENTS.md):
replace what changed, don't append a log. Commits from before the public release are in
the private development archive; "session N" and commit hashes in older docs point there._

## Now (2026-12-08)

- **One device:** the OnePlus 6 (`enchilada`). The maintainer's phone runs the first
  public release, **`cabebfa`**, since 2026-12-07: flashed from its release assets
  (checksums and `check-oneplus6` checked) and started the way a newcomer would, from the
  README and the runbook, which were fixed where they fell short (runbook log). Since
  2026-12-08 with `main`'s overlay synced (`make sync`) and the two sound files below
  copied by hand. Kernel: Mobian's `linux-image-6.18-sdm845` 6.18.65-1, pinned
  (ADR 0013); our copies of the pinned packages (`.deb` + source) are the `pin-…` releases.
- **Images:** manual `arm64.yml` runs build and check the release image (no key, no
  password; PIN, admin password and time zone at the first start, ADR 0022) and publish
  it as a pre-release `oneplus6-release-<commit>-run<id>` with `SHA256SUMS`; current:
  `oneplus6-release-83d5898-run48046357312` (2026-12-08: the first with the HiFi fix;
  `check-oneplus6` passed, `SHA256SUMS` matches the assets). The first public one (`cabebfa`, the phone's,
  the saved known-good set) is no longer published; its files are kept.
- **Which image:** images built from now on say it: `IMAGE_ID`, `IMAGE_VERSION` (commit,
  `-dirty`) and `BUILD_ID` (CI run, else `local`) in os-release, `image` in
  `phonectl status --json`. The phone's `cabebfa` doesn't yet: the next flash brings it.
- **Tests:** `make test` 313/313 (dev VM), `make test-release` 27/27 (the release VM's
  first start, without SSH), `make test-arm64` 12/12; CI runs `make test` on every pull
  request that isn't docs-only (those: the map's check only, seconds).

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
  The OnePlus 6 keeps no saved mixer state (`alsactl init` at boot, nothing stored), so
  the HiFi profile comes back after a restart; `phonectl volume --json` →
  `voice_call_only` says when only the earpiece is offered (ADR 0026 note, 2026-12-08).
- Agent-ready: `~/AGENTS.md` and the manual in `/usr/share/lpl/agents/`, the user layer in
  `~/.config/lpl/`, `phonectl user export|import` across a reflash (ADR 0020).
- First start of a release image: the clock at the build time before time sync, PIN,
  admin password, time zone, `ssh import` / `pair` (ADR 0022).

Not yet: voice calls (never, ADR 0004), disk encryption, screen rotation, CJK fonts in
the browser, a separate user account for agents.

## Known issues

One line each in the README ("Known issues") and in [TASKS.md](TASKS.md) ("Known issues
at launch"), with what is known about each further up in TASKS.

New (2026-12-08): **the release images lose the speaker and headphones** (only the
earpiece, PipeWire's "Voice Call" profile) after the first restart that follows sound use:
the mixer state stored at shutdown and restored at boot puts all WCD934x capture channels
on one link. Fixed in the OnePlus 6 device overlay from `oneplus6-release-83d5898-run48046357312` on (on the
maintainer's phone since 2026-12-08); the README has the workaround for older images.

New (2026-12-07): after a USB drop the phone's USB controller refused every suspend until
a restart (TASKS, "USB stuck after a drop"). A suspend that keeps failing is now reported
("Phone can't sleep", `suspend_failing` in `phonectl power status`; ADR 0018 note), not
repaired; VM-tested, on the phone since the 2026-12-08 sync (not seen there yet). Cause
and recovery are open.

## Workflow

Commit author addresses are enforced: merges + pre-push hook. The netconsole smoke check's CI
flake is fixed: the tests reloaded the fake USB controller, which the kernel doesn't
survive (a stale sysfs directory); now it is loaded once (TASKS).

One branch and pull request per task; the PR description is the session report; merged
(squash) only on the owner's "merge" (AGENTS.md). Maintainers install the pre-push hook
that keeps private values out (CONTRIBUTING). Planning chat: `docs/notes/planning-handoff.md`.

## Next

In the agreed order (2026-12-08, [planning handoff](docs/notes/planning-handoff.md)):

1. Daily use of the public release; the owner collects remarks. Meanwhile a YouTube
   Music terminal player may be built in the user layer (not part of the OS).
2. App sandbox v1, the `tui-net` profile only, then the first messenger in it
   ([proposal](docs/proposals/app-sandbox.md)); messages arrive at the next wake.
3. A separate user account for agents, with an ADR draft first (ADR 0020).
4. User-layer backup to the user's own repo: the spec first (TASKS, "After launch").

Later (TASKS): the USB / suspend root cause (may be the laptop), the headset / jack mic
bugs, the dark screen at power-on, the stuck keyboard pane, CrashDump (netconsole), the
sound card missing after some boots, push-to-talk, gestures, dock mode, disk encryption,
upstream reports (now also the WCD934x capture-link quirk).
