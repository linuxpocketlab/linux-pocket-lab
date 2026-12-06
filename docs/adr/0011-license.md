# 0011 — License: GPL-3.0-or-later (code), CC BY-SA 4.0 (docs)

- Status: accepted (owner decided 2026-11-24)
- Date: 2026-11-24

**Context:** The repo had no license (README: "to be decided"; candidates were
GPL-3.0-or-later and Apache-2.0). A license is needed before outside contributions or a
public release, and before we adapt third-party code such as Mobian's debos recipes.

**Decision:**
- Code — scripts, `phonectl`, the nav bar, the debos recipe and config files — is
  **GPL-3.0-or-later** (`LICENSE`, the full GPL-3.0 text). Files that allow comments carry
  `SPDX-License-Identifier: GPL-3.0-or-later` near the top.
- Documentation — `docs/` and every `*.md` file — is **CC BY-SA 4.0** (`LICENSE-docs`).

Reasons:
- Compatible with Mobian's GPL-licensed recipes, which we will adapt for device images.
- Matches the mobile-Linux ecosystem (Mobian, postmarketOS tooling, phosh and most
  phone userspace are GPL).
- Copyleft keeps forks and derived images open.

**Consequences:**
- New files get the SPDX header (code/config) or fall under `LICENSE-docs` (Markdown).
- Code copied from elsewhere must be GPL-3.0-compatible; keep its original copyright and
  license notice. **Don't copy AGPL code (e.g. Sxmo) without checking compatibility first**:
  combining GPL-3.0 with AGPL-3.0 code is allowed, but the AGPL terms then apply to that
  code (network-use clause), so decide case by case and record it.
- Apache-2.0 code can be included (one-way compatible with GPL-3.0); the reverse is not
  possible.
- Shipped Debian packages keep their own licenses; this covers only our repo.
