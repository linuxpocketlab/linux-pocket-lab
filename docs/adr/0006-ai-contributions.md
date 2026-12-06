# 0006 — AI-assisted contributions are welcome

- Status: accepted
- Date: 2026-11-14

**Context:** The project is agent-first by design and should be open source with a community.

**Decision:** AI-assisted work is welcome. A human reviews and signs off every change
(DCO `Signed-off-by`; required from the first public release on — while the repo is
private, the owner's review is enough). Contributors disclose AI use in the PR description. All context an
agent needs lives in the repo (AGENTS.md, STATUS.md, docs/). CI smoke tests are the safety net.

**Consequences:** Clear identity ("the mobile Linux built for agents to extend").
Some parts of the mobile-Linux community won't accept our patches upstream; we stay
downstream of Debian/Mobian, whose policies allow this (verify Mobian's).
