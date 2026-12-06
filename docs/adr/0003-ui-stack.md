# 0003 — UI stack: sway + foot + tmux, phonectl as single control point

- Status: accepted
- Date: 2026-11-14

**Context:** We need a terminal-first UI that also shows a graphical browser, an on-screen
keyboard and a nav bar, and that agents can drive and inspect.

**Decision:**
- sway (Wayland) as a thin compositor; layer-shell for keyboard and bar.
- foot full-screen terminal running tmux (session `main`); vtm stays an experiment.
- Nav bar as swaybar with click events (no extra bar dependency) for v0.
- wvkbd keyboard, lisgd gestures, browser in the sway scratchpad.
- Nav bar and overlay mechanism replaced 2026-11-28: own layer-shell bars and a browser
  workspace (ADR 0017).
- Every action goes through `phonectl <verb>`; state via `--json`; screen text via
  `tmux capture-pane`.

**Consequences:** Few dependencies, everything scriptable over SSH. swaybar may prove too
limited for a touch nav bar; a small custom layer-shell bar is the fallback.
