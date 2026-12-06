# 0002 — OnePlus 6 as the development phone

- Status: accepted
- Date: 2026-11-14

**Context:** The Redmi Note 8 (SM6125) has no ready port. We need hardware where display,
touch, GPU, Wi-Fi and audio already work on mainline so the work goes into the distro.

**Decision:** OnePlus 6 (not 6T), 128 GB / 8 GB RAM. Low-end reference later: an MSM8953
phone (Redmi Note 4X / Mi A1). Redmi Note 8 is a stretch port.

**Consequences:** Fast, well-supported dev target, also supported by Mobian. No DisplayPort
over USB-C (USB 2.0 port), so dock mode needs another phone or a USB display adapter (ADR 0005).
