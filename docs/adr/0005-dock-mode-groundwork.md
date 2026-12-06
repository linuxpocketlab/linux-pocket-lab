# 0005 — Dock mode is a future goal; groundwork in the MVP

- Status: accepted
- Date: 2026-11-14

**Context:** Using the phone with an external monitor + keyboard/mouse is attractive, but
the OnePlus 6 has no video out. The Fairphone 5 has DP over USB-C with partial mainline support.

**Decision:** Dock mode (with or without a dedicated dock) is a future goal. The MVP
includes cheap groundwork:
- multi-output sway config, `phonectl display`, `on-display-connect` hook
- nav bar and on-screen keyboard pinned to the built-in output
- tmux sessions as the workspace (a dock = another terminal attached to the same session)
- `phonectl mode phone|desk` profiles
- hardware keyboard/mouse first-class; `on-keyboard-connect` hides the OSK
- kernel: USB OTG/role switch + `gud` module
- wayvnc in the image; browser can run windowed; `desk_ok` field in app manifests
The VM has 2 virtual outputs to test this.

**Consequences:** ~1–2 days extra in phases 0–3; dock mode later is mostly configuration.
