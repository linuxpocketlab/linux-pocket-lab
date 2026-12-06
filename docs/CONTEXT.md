# Project context

**Vision:** [VISION.md](VISION.md): a minimal, stable and secure Linux for phones, a
foundation for software your agents build on demand.

Project name: **Linux Pocket Lab** (since 2026-12-02, ADR 0025), always three words;
short form and internal prefix `lpl`. Before that light-phone-linux (ADR 0009), and at
first the working name terminal-phone-linux (internal prefix `tpl`). Repo:
github.com/linuxpocketlab/linux-pocket-lab; the private development archive is
`light-phone-linux`.

_The "why" in one page. Decisions and their reasons are in `docs/adr/`._

## Goal

A minimal, keep-it-simple Linux for old phones: terminal-first, with a graphical browser
on top, designed to be extended by AI agents. Open source and public once there is
something to show; aiming for a community.

## Principles

- **Terminal-first:** a full-screen terminal (foot + tmux) is the main interface.
- **Agent-first:** everything is scriptable through one CLI (`phonectl`), state is
  machine-readable (JSON), config is text in git, and this repo carries all context.
- **Lightweight:** Debian packages, shell and Python stdlib. Few moving parts.
- **Modular / extensible:** apps are one-file manifests, behaviour hooks are scripts.
- **Private & secure:** encrypted disk, firewall deny-by-default, SSH keys only,
  agent runs as a non-root user.
- **Hardware-agnostic UI:** device differences live in device-specific files.

## Architecture (top of screen → hardware)

1. Nav bar (bottom): ◀ prev · ☰ launcher · ⌂ home · ⌨ keyboard · 🎤 voice · 🌐 browser · ▶ next; lisgd edge swipes
2. wvkbd on-screen keyboard; push-to-talk voice (whisper.cpp / Vosk → typed text or an agent)
3. Browser as an overlay (its own sway workspace, ADR 0017)
4. tmux (default) / vtm (experiment) as the multitasking engine
5. foot terminal
6. sway compositor + `phonectl`
7. Debian + Mobian kernels; OnePlus 6 first

## Scope

- **MVP:** boots on the OnePlus 6, Wi-Fi, tmux + nav bar + keyboard, browser overlay,
  usable for a full day without USB.
- **Non-goals:** voice calls, Android apps, a polished GUI app ecosystem.
- **Later:** mobile data + SMS (mainly 2FA); cheap-phone line (MSM8953 family);
  Redmi Note 8 as a stretch port.
- **Future goal — dock mode:** external monitor + keyboard/mouse, with or without a
  dedicated dock (a phone with DisplayPort over USB-C such as Fairphone 5; wayvnc meanwhile).
  The MVP includes cheap groundwork for it (ADR 0005).

## Roadmap

0. UI in QEMU (amd64 VM, then an ARM64 build check)
1. Boot on the OnePlus 6
2. Hardware working: display, touch, Wi-Fi, battery, power/suspend
3. Touch polish: gestures, tappable tmux tabs, keyboard layouts
4. Browser + voice
5. Mobile data / SMS; cheap-phone line

## Hardware

- Dev phone: **OnePlus 6** (not 6T), 128 GB / 8 GB RAM. No video out over USB-C (USB 2.0 only).
- Low-end reference later: Redmi Note 4X or Mi A1 (Snapdragon 625 / MSM8953).
- Development host: x86-64 Debian laptop → the UI is developed in an amd64 VM with KVM;
  ARM64 builds are checked separately (emulation is slow).

## Open questions

- EU trademark search (EUIPO TMview) for "Linux Pocket Lab" before launch (ADR 0025)
- Mobian's own policy on AI-assisted contributions
- tmux vs vtm as the long-term default
- Firefox vs qutebrowser
