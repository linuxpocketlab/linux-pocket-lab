# 0021 — Suspend, restart and power off through three sudo rules

- Status: accepted (owner, 2026-11-30: chose this option; text written by the builder)
- Date: 2026-11-30
- Extends ADR 0020 ("Sudo and root", the passwordless allowlist)

**Context:** the quick settings panel (accepted spec) has Suspend, Restart and Power off,
and agents get the same verbs. logind refuses all three to user `phone`: without polkit
(not installed) only root may ask (checked on the phone, 2026-11-30: `CanSuspend`,
`CanReboot`, `CanPowerOff` answer "Access denied").

**Decision:** one more entry in `/etc/sudoers.d/50-lpl`, without a password:

| Command, exactly (no further arguments) | Used by |
|---|---|
| `/usr/bin/systemctl suspend` | `phonectl suspend` |
| `/usr/bin/systemctl reboot` | `phonectl power restart` |
| `/usr/bin/systemctl poweroff` | `phonectl power off` |

Not chosen: **polkit** (a new daemon; its defaults also allow other actions to the local
session, and an SSH session would still be refused); **no new rights** (no Suspend and
Power buttons).

**Consequences:**
- Any process running as `phone`, agents included, can restart, switch off or suspend
  the phone. It can't read or change anything with these. A long press of Power already
  switched the phone off for whoever holds it.
- Suspend still locks first (`lpl-sleep.service`, ADR 0018: no lock, no suspend).
- Existing systems get the rules with `make sync` (the file is checked with `visudo`
  first).
- If polkit comes in for another reason, revisit: these rules could go.
- 2026-11-30 (owner): polkit came in once by hand with ModemManager (removed the same
  day). It must be a deliberate decision, e.g. in the mobile-data work, not a side
  effect of a package (TASKS).
- 2026-12-01: polkitd comes in with ModemManager (ADR 0023), but with a rule that grants
  nothing to anyone but root. These three sudo rules stay.
