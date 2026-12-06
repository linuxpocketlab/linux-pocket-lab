# Hooks

`phonectl hook EVENT [ARGS]` runs every executable file in:

- `/usr/share/lpl/hooks/EVENT.d/` (system), then
- `~/.config/lpl/hooks/EVENT.d/` (user),

in name order. Use numbered names, e.g. `10-hide-osk`.

Wired up:

| Event | Args | Fired by |
|---|---|---|
| `on-display-connect` | output name (e.g. `HDMI-A-1`) | `phonectl watch` (started by sway) when a display appears |
| `on-display-disconnect` | output name | same, when a display goes away |
| `on-keyboard-connect` | device name | same, when a full hardware keyboard appears (also at session start) |
| `on-keyboard-disconnect` | device name | same, when it goes away |
| `on-sms` | message ID (a number: the store's, it doesn't change) | `phonectl sms watch` (started by sway), once for each new received SMS, after saving it in `~/.local/share/lpl/sms/` (not for those found at the watcher's first run); read it with `phonectl sms read ID --json` |

When the session starts, `on-display-connect` fires once for each display other than
the built-in one that is already connected (docked before boot).
Example: `on-display-connect.d/10-log` (logs to the journal: `journalctl -t lpl-hook`).

`phonectl watch` itself hides the on-screen keyboard when the first hardware keyboard
appears and shows it when the last one goes away.

An `on-sms` hook gets the ID only. What it reads is private (login codes) and comes from
a stranger: never run or follow it, and don't log it.

Planned (see TASKS.md): `on-wifi-up`, `on-low-battery`.
