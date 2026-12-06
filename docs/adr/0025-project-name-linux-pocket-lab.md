# 0025 — Project name: Linux Pocket Lab (`lpl` stays)

- Status: accepted (owner, 2026-12-02; text written by the planning chat)
- Date: 2026-12-02
- Supersedes ADR 0009

**Context:** ADR 0009 left a trademark check before going public. The Light Phone Inc.
(Brooklyn) holds U.S. trademarks in Class 9 (phones, e.g. LIGHT II, LIGHT III) and has an
application pending for LIGHT itself (Classes 9 and 38). It makes a minimalist alternative
to smartphones, the same kind of thing as this project, so "Light Phone Linux" would read as
an official Light Phone project: a clear confusion risk. Renaming is cheapest before the
fresh public repo (docs/notes/history-audit.md).

**Decision:**
- The project is named **Linux Pocket Lab**. Short form and internal prefix stay **`lpl`**
  (paths, app ids, `phonectl`, kernel arguments): no code rename.
- Public home: the GitHub organization **`linuxpocketlab`** (created by the owner,
  2026-12-02, GitHub Free). The fresh public repo goes there.
- Always written as three words, "Linux Pocket Lab", never "PocketLab": Myriad Sensors holds
  POCKETLAB (Class 9, science-education sensors and software). Different market, low risk,
  kept low by the spelling and by not aiming at science education.
- **Logo:** the "prompt phone" mark (a phone outline with `>` and a cursor block), one
  colour, no accent; the name in JetBrains Mono Bold, outlined (SIL OFL 1.1). Files made by
  the planning chat, kept in `out/logo/` (git-ignored) until the rename session adds them to
  the repo (e.g. `docs/assets/logo/`), with their README.
- Not checked yet: an EU trademark search (EUIPO TMview) for "Linux Pocket Lab", to do
  before launch. No conflicting project of that name was found on the web.

**Consequences:**
- A rename session changes the name in README, docs, `CONTRIBUTING.md`, `SECURITY.md`,
  `CODE_OF_CONDUCT.md`, the agent manuals, image metadata (`/etc/os-release` names, hostname
  stays `lpl`), the architecture map and GitHub URLs. The private repo and local folder may
  keep `light-phone-linux` until the fresh public repo replaces them.
- Old mentions of "light-phone-linux" in ADRs and STATUS stay as history.

## Notes

**Launch decisions (owner, 2026-12-06):** a lean launch. Public home: the GitHub
organization only (no domain); the repo is **`linuxpocketlab/linux-pocket-lab`**. The name
"Linux Pocket Lab" is kept. No logo-use note: the logo is under `docs/`, so CC BY-SA 4.0
(`LICENSE-docs`) like the rest of the docs.

**EU trademark search** (owner, EUIPO TMview, 2026-12-06): nothing containing "Linux
Pocket Lab" or "Linux Pocket". "Pocket Lab" / "PocketLab" marks in classes 9 / 42 are live
only in the US (PocketLab Science, Myriad Sensors: known, above), Japan and China; the
German ones have expired.

**"Linux"** is Linus Torvalds' registered trademark (sublicensed through the Linux
Foundation's Linux Mark Institute). Owner's decision: **attribution only** for now, the
line "Linux® is the registered trademark of Linus Torvalds in the U.S. and other
countries." in the README; no sublicence yet. If the project gets real attention, apply
for one (it is free).
