# 0001 — Debian base, Mobian approach

- Status: accepted
- Date: 2026-11-14

**Context:** Candidates were postmarketOS (Alpine), Debian/Mobian and Arch. Criteria:
security, stability, phone support, and fit with an agent-first, public project.
postmarketOS forbids generative-AI contributions (policy updated Feb 2026). Debian's
GR 2026-002 (Aug 2026) allows responsible use of generative AI with full contributor
responsibility. Arch is rolling and Arch Linux ARM is unofficial.

**Decision:** Debian stable userspace, images built with debos, phone kernels from Mobian.

**Consequences:** Strong stability/security story and AI-compatible upstream. We give up
postmarketOS's wider device list and generic ports; kernels for extra device families
(e.g. MSM8953) must be packaged by us. Check Mobian's own contribution policy.
