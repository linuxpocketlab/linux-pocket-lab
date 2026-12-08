<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/logo/lpl-logo-horizontal-dark.svg">
    <img src="docs/assets/logo/lpl-logo-horizontal.svg" alt="Linux Pocket Lab" width="338">
  </picture>
</h1>

_A minimal, stable and secure Linux for phones: a foundation for software your agents
build on demand._

[![ci](https://github.com/linuxpocketlab/linux-pocket-lab/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/linuxpocketlab/linux-pocket-lab/actions/workflows/ci.yml)
[![arm64](https://github.com/linuxpocketlab/linux-pocket-lab/actions/workflows/arm64.yml/badge.svg?branch=main)](https://github.com/linuxpocketlab/linux-pocket-lab/actions/workflows/arm64.yml)

## Vision

Full text: [docs/VISION.md](docs/VISION.md).

- **A small, solid foundation for an agentic world.** A phone base that is small enough to
  understand completely, stable enough to build on and secure enough to let an AI agent
  work on it: Debian, a terminal, one control command, text config in git.
- **Software on demand, and software you can throw away.** You describe what you need and
  an agent on the phone builds it in your own layer; when it stops being useful, you
  delete it, and the phone underneath doesn't care.
- **Sharing what people build.** Small apps, hooks, recipes and specs that others can
  adopt or regenerate, made safe to run by sandboxed apps and a separate user for agents
  (both on the roadmap).

## What it is today

**Linux Pocket Lab** (`lpl`) is a minimal, terminal-first Linux distribution for old
phones, built to be used and extended by AI agents as much as by people. The interface is
a full-screen terminal (foot + tmux) on sway, with a status bar, a small nav bar, an
on-screen keyboard, a PIN lock screen and Firefox ESR as an overlay. One command,
`phonectl`, does everything the buttons do and reports state as `--json`, so scripts and
agents use the phone the same way you do. It is Debian 13 (trixie) with Mobian's kernel
for the phone, developed in a phone-shaped VM first. No phone calls, by design.

## Status

**Early development, one device:** the OnePlus 6 (`enchilada`, **not** the 6T). It runs
every day on one of them, but it is not a finished phone OS. CI builds and checks a
release image and publishes it as a **pre-release**; read "Before you start" and "Known
issues" first. What works and what's next: [STATUS.md](STATUS.md).

## Before you start

- **No phone calls, and no emergency calls.** This system has no voice calls by design
  ([ADR 0004](docs/adr/0004-scope-no-calls.md)); mobile data and receive-only SMS are
  new. **Do not use it as your only phone.** Keep another way to
  call for help.
- **Flashing erases the phone.** Unlocking the bootloader wipes all data, and flashing
  replaces Android.
- **Back up the phone's unique partitions first** — modem data (IMEI, radio
  calibration), `persist` (sensor and Wi-Fi calibration) and the OnePlus partitions. They
  can't be downloaded anywhere if lost. The runbook's step 3 shows how, with a temporary
  recovery booted into RAM: [docs/flashing-oneplus6.md](docs/flashing-oneplus6.md#3-back-up-the-unique-partitions--before-anything-else).
  Keep a copy off the laptop.
- **Know the way back:** the runbook's "Back to stock Android" section, before you need it.
- **No disk encryption yet.** Whoever has the phone can read its data, PIN or not.

## Quick start: OnePlus 6

You need a OnePlus 6 with an **unlocked bootloader** (unlocking wipes it), its unique
partitions backed up (above), a clone of this repo, and a Debian or Ubuntu laptop with
`fastboot`, `gh` (logged in: `gh auth login`), `zstd`, `debugfs` (`e2fsprogs`) and about
5 GB free. The full runbook is [docs/flashing-oneplus6.md](docs/flashing-oneplus6.md).

1. **Release assets:** take the newest `oneplus6-release-…` pre-release under this repo's
   [Releases](https://github.com/linuxpocketlab/linux-pocket-lab/releases). Download it,
   check `SHA256SUMS`, unpack the rootfs, check `SHA256SUMS.img` and run the image checks:
   the commands are in the runbook's [step 0](docs/flashing-oneplus6.md#0-download-and-check-a-release).
2. **Flash** `boot` and `userdata` with `fastboot`: runbook [step 5](docs/flashing-oneplus6.md#5-flash)
   (how to get into fastboot, the release commands, the messages you can ignore). The
   first boot copies firmware from the Android partitions and restarts once.
3. **First start** on the phone: choose a PIN (6 to 12 digits), then an admin (root)
   password, then the time zone (optional, UTC by default; later `phonectl timezone
   NAME`). Wi-Fi: `phonectl wifi connect NAME` (no admin password needed). The release
   image has no SSH key and no password built in; remote login is off until you add a
   key on the phone (admin password): `phonectl ssh import gh:YOUR_GITHUB_NAME`, or
   `phonectl ssh pair` and then `make pair` on the laptop (over USB). Runbook:
   [after a release flash](docs/flashing-oneplus6.md#after-a-release-flash).

**Your own build** instead: `make image-oneplus6-release` (as CI does), or
`make image-oneplus6-firstboot` for a development image. Development images carry your
laptop's SSH key (for you and root) and the PIN `1234`: fine for a phone on your desk,
never for one you hand to someone ([ADR 0022](docs/adr/0022-release-image.md)).

## Try it in a VM (no phone needed)

On a Debian or Ubuntu laptop with KVM:

```sh
make setup     # once: QEMU, KVM access, debos (package, or docker image on Ubuntu 22.04)
make image     # build the VM image into out/
make vm        # boot it: a phone-sized window
make test      # headless smoke test (a few minutes)
```

The development VM starts unlocked; its user is `phone` with the PIN / password `1234`,
and your SSH key (from `~/.ssh`) is built in: `make ssh`. That is for development only.

## Using it

- **Nav bar** (bottom): ◀ ▶ switch tmux windows, ☰ launcher, ⌂ home (the terminal),
  ⊕ browser, ⌨ keyboard.
- **Status bar** (top): tap it for quick settings (Wi-Fi, Bluetooth, mobile data,
  brightness, volume, suspend, restart, power off).
- **Power button:** short press locks and switches the screen off; again switches it on.
- **Volume keys:** the volume of the speaker, or of the headphones while plugged in (sound
  through PipeWire). An orange dot in the status bar: a microphone is recording.
- **Everything else:** `phonectl help` in the terminal, e.g. `phonectl wifi connect
  NAME` (no admin password needed), `phonectl font bigger`, `phonectl user export` (your settings, before a reflash).
- **Agents on the phone:** see [Agent-ready](#agent-ready).

## Agent-ready

An AI agent (e.g. Claude Code) working on the phone, in its terminal or over SSH, finds
its context already there in every image ([ADR 0020](docs/adr/0020-agent-context-user-layer.md)):

- **Entry point:** `~/AGENTS.md` (and `~/CLAUDE.md`, a link to it) in the home of user
  `phone` points to the manual in `/usr/share/lpl/agents/`: what this phone is, the
  rules (run as `phone`, no root, don't touch the lock screen, SSH or network security
  unless asked, commit every change), recipes, logs and debugging, how to save and
  restore.
- **One control point:** `phonectl` with `--json` state for everything (screen, lock,
  Wi-Fi, battery, apps, windows), so an agent reads the phone instead of guessing.
- **Its own place to work:** the user layer, `~/.config/lpl/` (a git repository: apps,
  hooks, settings) and `~/.local/bin/`. System files stay as the image made them;
  `phonectl user export` / `import` carry the layer across a reflash.
- **Back to the project:** changes worth keeping for everyone are written up as
  proposals for this repo, which stays the source of truth.

## Known issues

On the OnePlus 6 (details and progress: [TASKS.md](TASKS.md), "Known issues at launch"):

- **Headphone jack, built-in mic:** while anything is plugged in, the bottom (default)
  microphone records silence; the top one works.
- **Headphone jack, headset mic:** a headset's own microphone records nothing (one headset
  tried).
- **Sound after waking:** once, the speaker played garbled after a suspend with a browser
  stream open; closing the tab fixed it.
- **Dark screen at power-on:** once the screen stayed dark through a whole boot though the
  phone was up; Power twice brings the PIN pad.
- **Keyboard stops typing:** a few times letters from the on-screen keyboard stopped
  reaching the terminal (once only in one tmux pane); a new window typed fine. Cause unknown.
- **Qualcomm CrashDump Mode:** 4 times in about 9 days (3 at a reboot, 1 while running);
  hold Power about 20 s to start again. Below Linux; cause unknown.
- **No sound card after some boots** (3 of 29): a service reconnects the audio DSP and the
  card comes back by itself.
- **Only the earpiece after a restart** (images before `oneplus6-release-83d5898-run48046357312`): the speaker
  and the headphones are gone once the phone has restarted after playing sound. Fixed from
  that pre-release on; on an older image, as root: `systemctl mask alsa-restore.service`,
  `rm /var/lib/alsa/asound.state`, then restart.
- **USB link to the laptop:** it dropped once and left the phone unable to suspend (the
  screen goes dark, the phone stays awake); a restart fixes it, another laptop port helped.
  Newer builds say "Phone can't sleep" when this happens.

Also: no screen rotation, no disk encryption yet, receive-only SMS, and Ctrl / Alt on the
on-screen keyboard only with its first layer (`!` and `?` are ⇧ 1 and ⇧ .).

## Project

- **Decisions:** [docs/adr/](docs/adr/), one file each; goals and non-goals:
  [docs/CONTEXT.md](docs/CONTEXT.md); how it fits together: the
  [3D architecture map](docs/architecture/) (open `index.html`).
- **AI-assisted development:** most of this project is written by AI agents (Claude Code),
  with a human owner who decides and reviews. AI-assisted contributions are welcome; a
  human reads and signs off every change and says in the pull request which tool was used
  ([ADR 0006](docs/adr/0006-ai-contributions.md)). All the context an agent needs is in the
  repo: [AGENTS.md](AGENTS.md).
- **Contributing:** [CONTRIBUTING.md](CONTRIBUTING.md). Every commit needs a DCO sign-off
  (`git commit -s`). Conduct: [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). Security problems:
  [SECURITY.md](SECURITY.md), not a public issue.
- **Licence:** code GPL-3.0-or-later ([LICENSE](LICENSE)), documentation CC BY-SA 4.0
  ([LICENSE-docs](LICENSE-docs)); [ADR 0011](docs/adr/0011-license.md). Debian and Mobian
  packages in the images keep their own licences.
- **Logo:** [docs/assets/logo/](docs/assets/logo/). The name in it is set in JetBrains Mono
  Bold (SIL Open Font License 1.1) and outlined, so no font file is needed.

Linux® is the registered trademark of Linus Torvalds in the U.S. and other countries.
