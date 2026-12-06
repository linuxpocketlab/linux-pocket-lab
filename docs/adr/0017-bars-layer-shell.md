# 0017 — Own status bar and nav bar (gtk-layer-shell); browser overlay on its own workspace

- Status: accepted (owner, 2026-11-28: new packages and own nav bar)
- Date: 2026-11-28 (session 19, UI round 1). Replaces the swaybar nav bar and the
  scratchpad overlay of ADR 0003, and the nav bar mechanism of ADR 0014.

**Context:** on the real phone the nav bar sat above the on-screen keyboard and the
browser overlay could cover it (and with it the way to close the keyboard). The notch
area needs a status bar. Causes, read in the sway 1.10.1 and wvkbd 0.15 sources:
- sway gives layer-shell surfaces their reserved space layer by layer, top layers first.
  wvkbd is in the *top* layer (fixed), swaybar in dock mode in the *bottom* layer, so the
  keyboard got the screen edge.
- Floating windows draw above the bottom layer, and a floating overlay sized once doesn't
  follow when the keyboard changes the free space.
- swaybar's overlay-layer modes either reserve no space or ignore input.

**Decision:**
- One small Python GTK program, `/usr/share/lpl/bars.py`, draws both bars as layer-shell
  surfaces in the **overlay** layer with an exclusive zone: nav bar at the very bottom,
  status bar at the top as high as the notch (`device.conf` `notch_height`, 0 = none;
  `statusbar_inset` for rounded corners; clock left, Wi-Fi and battery right).
- New Debian packages `gir1.2-gtklayershell-0.1` + `libgtk-layer-shell0` (334 kB;
  Python GTK was already there for the lock screen).
- `phonectl bar run` (from the sway config) starts and restarts it for the session;
  `bar status --json`, `bar restart`. With `lock_on_start=yes` it starts the bars only
  once the lock holds, so nothing tappable exists before it and a failed lock leaves no
  bars (ADR 0014).
- **Browser overlay = its own sway workspace, `web`:** the window is tiled there, so it
  fills the space between the bars and the keyboard and resizes with it. Toggle switches
  between `web` and workspace `1`; window mode moves it next to the terminal.

- **Nav bar feel** (session 19): a button flashes orange on every press (`nav_flash_ms`).
  With `browser_preload=yes` (`device.conf`; OnePlus 6) `phonectl browser preload` starts
  Firefox hidden once the lock holds; while a start runs, phonectl keeps
  `$XDG_RUNTIME_DIR/lpl-browser-starting` and ⊕ shows a moving dot. ◀ ▶ ⌂ ☰ leave the
  overlay for the terminal; closing the browser's window does too (`phonectl watch`).

- phonectl starts Firefox with `MOZ_CRASHREPORTER_DISABLE=1`: its crash reporter window
  appeared on the phone after a session restart. `lpl.js` sets
  `toolkit.startup.max_resumed_crashes=-1`: after repeated crashes Firefox asked for
  Troubleshoot Mode in a window phonectl doesn't recognise, so the browser never appeared.

**Consequences:**
- A preloaded browser costs memory all the time, and ⊕ is only instant until the browser
  is closed (it is not started again by itself).
- The bars also stay on top of full-screen windows. Only the lock screen covers them.
- A bar process (GTK) runs all the time and asks `phonectl bar status` every 10 s.
- Checked by `make test`: reserved sizes, browser size in both modes with the keyboard,
  real taps on the nav bar below the keyboard, lock on start.

**Addition (owner, 2026-11-30): the quick settings panel lives in this process.** As a
process of its own (the accepted spec) it opened with a visible lag on the phone: about
0.7 s, 0.25 s of it only loading GTK. Chosen over trimming that, or a second resident
process: `bars.py` imports `quick.py`, builds the panel on a tap and destroys it on
close; `phonectl quick` talks to it over `$XDG_RUNTIME_DIR/lpl-quick.sock`. Price: an
error that ends the panel's process ends the bars too (`bar run` restarts them), and no
bars means no panel. In the VM `quick show` went from about 0.16 s to 0.06 s.

