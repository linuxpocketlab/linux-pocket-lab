# 0007 — Develop the UI in a phone-shaped amd64 VM

- Status: accepted
- Date: 2026-11-16

**Context:** The dev host is x86-64; emulating ARM64 is ~5–10× slower. The UI layer
(sway, foot, tmux, wvkbd, phonectl) is architecture-independent.

**Decision:** Day-to-day work in an amd64 Debian VM with KVM, rendering at the OnePlus 6
resolution (1080×2280) with the phone's output scale (2.5), shown zoomed-to-fit on the
laptop. Two virtual outputs (dock-mode testing). Direct kernel boot (no bootloader).
Overlay files are synced into the running VM (`make sync`) instead of rebuilding.
An ARM64 build + boot check runs separately before milestones.

**Consequences:** Fast loop and device-accurate layout and screenshots. Architecture-specific
issues show up later, at the ARM64 check or on the phone.
