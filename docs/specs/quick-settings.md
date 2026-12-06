# Quick settings panel — spec

- Status: **accepted** (owner, 2026-11-28); **built** 2026-11-30 (session 25), to be
  checked on the phone by the owner (all works); notes at "Open questions" and "Built"
- Related: ADR 0003 (UI stack, phonectl), ADR 0012 (lock screen, same build approach),
  ADR 0005 (dock mode), ADR 0017 (the top status bar and nav bar, `bars.py`)

## Goal

A small pull-down panel from the top bar for the controls a phone user touches many
times a day: brightness, volume and a few toggles. A quality-of-life feature, so it must
stay **simple, fast and calm**: one screen, no pages, no settings app.

## Principles

1. **phonectl first.** Every control is a `phonectl` verb before it is a button. The
   panel is only a touch front end; agents and scripts get exactly the same controls.
2. **Simple.** One panel, fixed set of controls, no tabs, no animations beyond a short
   slide. If something needs more than one tap to explain, it doesn't belong here.
3. **Touch-sized.** Targets ≥ 48 logical px high; sliders full width.
4. **Same look as the rest.** Dark background, light text, the nav bar's accent colour
   for "on" states and press feedback. Same font as the top bar.
5. **Lightweight.** One Python file with GTK 3 + layer shell, like the lock screen
   (`lock.py`). No daemon of its own: the panel lives in the status / nav bar process
   (`bars.py`), which runs anyway (owner, 2026-11-30; first version: a process that
   started on open and exited on close, about 0.7 s to open on the phone).

## Non-goals (v1)

Notification list, network/Bluetooth device pickers, per-app settings, user-configurable
tiles, animations, themes. (See "Later".)

## Open and close

- **Open:** tap anywhere on the top status bar → `phonectl quick show`.
  Later: swipe down from the top edge (lisgd), same verb.
- **Close:** tap outside the panel, swipe up on it, tap the top bar again, or press Power.
  → `phonectl quick hide`. `phonectl quick toggle` for keys/gestures.
- Closes automatically when the screen locks. Never shown over the lock screen.
- Only on the built-in output (ADR 0005); nothing on a second display.

## Layout (built-in screen, ~432 × 912 logical px at scale 2.5)

```
┌──────────────────────────────────────┐  ← top bar (notch area) stays visible
│ 87 % ▲ charging        MyNet  ◔ 14:32│  info line: battery %, state, Wi-Fi name, time
├──────────────────────────────────────┤
│ ☀  ━━━━━━━━━━━━━━●━━━━━━━━━   60 %   │  brightness slider
│ 🔊 ━━━━━━━━━━●━━━━━━━━━━━━━   45 %   │  volume slider (tap icon = mute)
├──────────────────────────────────────┤
│ [ Wi-Fi ] [ Bluetooth ] [ Rotate ] [⌨]│  toggles: accent colour when on
├──────────────────────────────────────┤
│   [ Lock ]   [ Suspend ]   [ Power… ]│  actions; Power… asks: Restart / Power off
└──────────────────────────────────────┘
        (rest of the screen dimmed; tap = close)
```

Height: content only (about 40 % of the screen). Width: full screen.

## Controls v1 and the phonectl verbs behind them

| Control | Verb(s) | Notes |
|---|---|---|
| Info line | `phonectl status --json` | read once on open, refresh every 2 s while open |
| Brightness | `phonectl brightness [get|set N|+N|-N] [--json]` | 0–100 %, never 0 (min ~5 %) so the screen can't go black by accident |
| Volume | `phonectl volume [get|set N|+N|-N|mute|unmute] [--json]` | PipeWire's default output through `wpctl` (since ADR 0026; ALSA mixer controls before) |
| Wi-Fi | `phonectl wifi on|off` (+ existing `status`) | toggle only; picking a network stays `phonectl wifi connect` |
| Bluetooth | `phonectl bt on|off|status [--json]` | toggle only, no pairing UI in v1 |
| Mobile data | `phonectl data on|off|status [--json]` | added 2026-12-01 (ADR 0023): "on" / "connecting" / "off" or why; a tap while connecting stops it; no modem: no tile |
| Sleep | `phonectl sleep on|off|status [--json]` | added 2026-12-03 (ADR 0018): on = suspend when locked, off = stay awake when locked; writes `suspend_when_locked` in `~/.config/lpl/device.conf` |
| Rotation lock | `phonectl rotate lock|unlock|status` | depends on the rotation feature; hide the tile until it exists |
| Keyboard | `phonectl kbd toggle` (exists) | |
| Lock | `phonectl lock` (exists) | closes the panel first |
| Suspend | `phonectl suspend` | locks before suspend (UI/UX round 1, C) |
| Power… | `phonectl power restart|off` | confirmation step inside the panel |
| Panel | `phonectl quick show|hide|toggle|status [--json]` | asks the bars over a socket; `quick state` gives what the panel shows |

Slider changes apply immediately; debounce to at most ~10 calls/s.

## Implementation notes

- `/usr/share/lpl/quick.py`: GTK 3 window on the layer-shell **overlay** layer, anchored
  top/left/right, no exclusive zone, on-demand keyboard focus none. Packages:
  `python3-gi`, `gir1.2-gtk-3.0` (already in the image for `lock.py`) +
  `gir1.2-gtklayershell-0.1` (already in the image for `bars.py`, ADR 0017).
- A tap on the status bar opens / closes the panel directly in the bars process (not
  through `phonectl`, for speed). `phonectl quick` reaches the same panel over
  `$XDG_RUNTIME_DIR/lpl-quick.sock`.
- Permissions: brightness through logind's `SetBrightness` (as `phonectl power` does),
  **not** the `video` group, which `phone` isn't in (owner, ADR 0020); restart/power off
  via logind (check first: without polkit, which isn't installed, logind may refuse it to
  a user); no new sudo rules if avoidable.
- Device specifics (backlight node name, minimum brightness, which tiles exist) go in
  `/etc/lpl/device.conf`, not in the code.

## Tests

- Smoke checks (VM): every new verb returns valid JSON with `--json`; `quick show`
  creates the surface, `quick hide` removes it; screenshot `out/screenshots/quick.png`.
- Brightness in the VM: no backlight → verb reports `available: false`, tile hidden.
- On the phone (checklist): sliders change brightness/volume live; toggles reflect the
  real state after reopening; panel never appears over the lock screen.

## Open questions

1. **Backlight (OnePlus 6)** — found on the phone, 2026-11-30: one node,
   `/sys/class/backlight/ae94000.dsi.0` (type `platform`), raw 0–1023, root-owned (hence
   logind). `device.conf` names it, with `brightness_min=5` (raw 51). **Open:** whether
   5 % is the right floor (judge by eye); percent maps linearly to raw, so the low end
   may feel coarse.
2. **Volume (OnePlus 6)** — found on the phone, 2026-11-30: card 0 `O6`; speaker = amp
   MAX98927 on `MultiMedia3` → `QUAT_MI2S_RX` (UCM `OnePlus/enchilada/HiFi.conf`, which
   names **no** volume control for it). The amp's two controls: `Speaker Volume` 0–6
   (3 to 21 dB, 3 dB steps) and `Digital Volume` 0–127 (−16 to +15.75 dB, 0.25 dB). The
   verb adds their dB: 100 % = **16 dB**, what the driver sets by itself
   (`volume_max_db`: nothing here protects the speaker). Owner by ear: with the full
   range the phone was silent below about 64 %, where `Speaker Volume` went to 1; so
   steps 0 and 1 evidently give no sound (inferred; the driver's dB table says 3 and
   6 dB). With `Speaker Volume:2` the slider keeps it at 2 or more (whole range audible,
   owner), and 0 % was then not silent (owner). **Mute:** no switch (`Amp DSP Switch` is
   the brownout DSP, read in the kernel's `max98927.c`), so `volume_mute=Speaker
   Volume:0`: 0 % and `volume mute` set that value; mute keeps the percent to come back
   to (`~/.local/state/lpl/volume-muted`); works on the phone (owner). **Open:**
   headphones (`RX1`/`RX2 Digital Volume`) are not covered.
   **Since PipeWire (ADR 0026, 2026-12-06):** the verb sets PipeWire's software volume
   on the current output (speaker, or headphones while plugged in), its mute is
   PipeWire's; the amp stays at the 16 dB above, so 100 % is as loud as before. The
   `volume_*` keys are gone. **Open:** whether the low end is audible on the speaker now
   (by ear).
3. The top bar shows the time now: should the tmux status line stop showing it? (Not
   changed. The panel shows the time too, as the layout above has it.)
4. Dock mode: should the panel open on the external display when docked? (v1: no, built
   as no.)

## Built (2026-11-30): where it differs from, or adds to, the text above

- Suspend, restart and power off need three sudo rules (ADR 0021, owner).
- No rotation tile (the feature doesn't exist). The keyboard tile closes the panel and
  has no on state (wvkbd's visibility can't be read).
- A tap on a nav bar button closes the panel too (it is outside it).
- Wi-Fi and Bluetooth off are rfkill blocks: kept across reboots.
- The panel is anchored on all four edges (for the dimmed area), inside the space the
  bars and the keyboard leave.
- The panel opens with the state it last had (read once when the bars start) and reads
  the current one right after: for a moment it can show an older value. What the user
  has already touched is not overwritten.
- Without running bars there is no panel (`quick show` fails; locking is unaffected).
  An error in the panel that ends the process takes the bars down too (they restart).

## Later

Swipe-down gesture; notification list under the controls; flashlight; do-not-disturb;
VNC on/off tile for dev images; user-configurable tiles (TOML in `~/.config/lpl/`).
