# 0018 — Power button: lock and screen off; lock before every suspend

- Status: accepted (owner, 2026-11-28: the behaviour; mechanism proposed by the builder).
  Amended 2026-12-02 (session 38): suspend when locked, decisions by the planning chat
  (owner delegated), mechanism by the builder. Notes 2026-12-03 (session 39): self-wakes,
  console flash, Power twice, USB unplug (builder, owner's test day); see the end.
  Amended 2026-12-03 (session 41, owner's test day): PIN pad timeout, Sleep tile
- Date: 2026-11-28 (session 19, UI round 1 group C)

**Context:** on the phone a short press of Power did nothing (`HandlePowerKey=ignore`
from `mobian-tweaks-common`, no sway binding), the screen never switched off, and after
a suspend the session woke **unlocked**.

**Decision (owner):** a short press switches the screen off and locks; suspend on the
button comes later. The phone always locks before any suspend. A long press is left as
it was (logind powers off).

**How:**
- sway: `bindsym --locked --release XF86PowerOff exec phonectl power button`. On
  release, so a long press doesn't also trigger it; `--locked`, so it wakes the screen
  of a locked phone. Our own `logind.conf.d` drop-in sets `HandlePowerKey=ignore`,
  `HandlePowerKeyLongPress=poweroff` in all images (Mobian's package sets the same).
- `phonectl power button` toggles; `blank`, `wake`, `status --json`. Blank: **lock
  first** (if the lock doesn't hold, the screen stays on, visibly), then touch input off
  (no wrong PINs typed in a pocket) and sway's output power off for the built-in screen.
  Wake: output on, write the backlight brightness again (logind `SetBrightness`), touch
  on.
- While the screen is off the **lock screen ignores all input** and drops a half-typed
  PIN (flag file `$XDG_RUNTIME_DIR/lpl-screen-off.<sway socket>`): on the phone, taps on
  the dark screen typed PIN dots although sway reported the touchscreen disabled.
- The brightness write is a safeguard: on 2026-11-28 the OnePlus 6 panel once stayed dark
  after `output power on` until the brightness was written (after about an hour off). Two
  tests later that day (5 s; 2 min and locked) came back without it. Cause unknown.
- **No screen off/on at start-up** (tried 2026-11-28 as `screen_cycle_on_start`, removed
  2026-11-29): on the phone it once left the display driver failing on every frame
  (`dpu ... ctl start interrupt wait failed`, starting right after the screen came back
  on): the whole UI lagged, with a pink, shifted picture, until a restart.
- **Lock before suspend:** `lpl-sleep.service`, `Before=sleep.target` and *required* by
  it: `sleep-hook.sh pre` runs `phonectl lock` as the session's user; if the lock fails,
  there is no suspend (fail closed). After the resume (unit stop) it records the time and
  runs `phonectl power wake`; a button press within 2 s of a resume is ignored, as it is
  the one that woke the phone.
- Not a script in `/usr/lib/systemd/system-sleep/`: systemd-sleep freezes `user.slice`
  before running those (257, `sleep.c`), so sway could not answer. The locker starts in
  a scope of the user's systemd manager, so stopping the service doesn't kill it.

**Consequences:**
- The button uses the same output off/on calls. 10 quick off/on cycles on the phone
  (2026-11-29) gave no driver errors; each wake logs one failed page flip and shows a pink
  first frame now and then (harmless; owner). Not yet checked after a long time off. Why
  the start-up cycle broke the driver is unknown. If a button wake ever does: switch the
  screen off by brightness 0 instead.
- With the screen off the phone stays awake (about 50 mA measured on 2026-11-28, against
  115–230 mA with the screen on). Suspend on the button, and an idle timeout, are later
  work. (2026-12-02: suspend when locked, below.)
- Anything that suspends (`systemctl suspend`, later logind idle actions) is covered.
  Hibernate and hybrid sleep use the same `sleep.target`.
- `make test`: the VM's power key (lock + off, on, PIN), a real suspend woken over QMP
  (lock finished before `PM: suspend entry`), and no suspend when the lock can't hold.
  The panel and the real button can only be checked on the phone.

## Amendment 2026-12-02: suspend when locked

**Context:** the phone never suspended by itself (round 2 P1): locked with the screen off
it drew 155 mA with mobile data on, 75 mA with data off (19–39 h), the floor awake about
50 mA. Measured on the phone (2026-12-02, unplugged, over Wi-Fi SSH, Claude Code closed,
data on, locked, screen off, `phonectl suspend`; s2idle is the only sleep state):

- **22.5 min suspended: 2905 → 2892 mAh, about 35 mA** (the gauge counts whole mAh: ±3
  mA), against 155 mA awake. Woken by Power: the PIN pad came up and took the PIN;
  mobile data was still connected (same address), Wi-Fi reconnected within 6 s (ath10k
  leaves the network at every suspend: no wake-on-WLAN). An SMS sent 14 min before the
  wake was saved at the resume, "New SMS" shown; it did not wake the phone. logind saw the
  waking press ("Power key pressed short"): the key event reaches user space.
- A first try woke **by itself** after 14 min, no wakeup source counted (not Power: no
  press logged); at that moment the network detached the modem ("detach-with-reattach")
  and mobile data ended ("dropped", which `data status` keeps).
- **An SMS can't wake the phone today.** The wakeup sources enabled: Power, the PMIC's
  RTC (alarm timer), the charger (plugging in wakes it), IPA (counted nothing). The modem's
  QRTR channel (`…remoteproc:glink-edge.IPCRTR…`, the one ModemManager's QMI uses) can
  wake but is disabled. **Not enabled:** in those 22 min the modem's glink interrupt fired
  124 times (once every 11 s) without any SMS; if each became a wakeup the phone would
  hardly sleep. It needs ModemManager to quiet the modem's indications while suspended,
  then a measurement (TASKS, with the periodic wake).

**Decision (planning chat, owner delegated):**
- **Suspend when locked and the screen has been off for 30 s, only on battery** (no USB
  or charger power: on the desk it stays awake). device.conf `suspend_when_locked=yes`,
  `suspend_delay=30`; the user layer may override both. Missing keys mean yes / 30 (a
  `make sync` never changes the phone's device.conf).
- **Woken with the screen off** (anything but Power: the charger, the network, the RTC):
  suspend again after the delay.
- **Inhibit** for agents and long jobs: `phonectl power inhibit [--why TEXT] -- CMD`,
  listed by `phonectl power status`. Our own mechanism under `$XDG_RUNTIME_DIR`: logind's
  inhibitors need polkit, which grants `phone` nothing (ADR 0023). While one is held the
  phone doesn't suspend by itself; `phonectl suspend` (and the panel's Suspend) still do.
  Power only blanks the screen (it never suspended), so with an inhibit held a press of
  Power leaves the phone awake and dark until the job ends, then the delay runs.
- **No new daemon:** hung on the screen-off path.
- After a resume the SMS watcher looks for new messages; `data status` keeps the reason
  if the connection dropped.

**How (builder):**
- `phonectl power blank` (the Power button; the panel's Lock only locks) locks, switches
  the screen off, then starts `phonectl power autosuspend` in the background: one per sway session
  (a file lock), it lives only while the screen-off flag exists and looks every 5 s
  (delay / 4 for short delays). It suspends (the same sudo rule as `phonectl suspend`,
  ADR 0021) once nothing has blocked it for `suspend_delay` s: the setting, the lock held,
  on battery (a battery present, no supply `online`, the battery not `Charging` / `Full`
  / `Not charging`), no inhibit. After asking it waits for the resume (`/run/lpl-resumed`
  changes; 60 s at most), then counts again. A failing suspend ends it (logged in
  `~/.cache/lpl-autosuspend.log`, as is each suspend).
- **After a resume the screen stays as it was:** `sleep-hook.sh post` runs `phonectl power
  resumed`, which switches the screen on only if it was on before the suspend (a
  `phonectl suspend` from the panel). Was it off, it stays off and the waiter (still
  there, else started again) counts the delay; the press of Power that woke the phone
  arrives in sway as a normal press and switches the screen on (screen off → on; the 2 s
  "press that woke it" rule only applies to a screen that is on).
- Inhibit: `power inhibit` writes `$XDG_RUNTIME_DIR/lpl-inhibit/PID.json` (why, command,
  pid, since), locked (`flock`) before it gets its name, runs CMD with that lock
  inherited, passes TERM / HUP on and CMD's exit status back, then removes the file. A
  file whose lock is free is stale and removed by the next reader. Blocked during a
  release phone's first start (it runs any command).
- The SMS watcher subscribes to logind's `PrepareForSleep`: false (resumed) → a look 2 s
  later.

**Consequences:**
- Locked in a pocket on battery: about 35 mA with data on instead of 155 mA (to be
  measured over an hour with auto-suspend). Every Power wake now has Wi-Fi back after a
  few seconds; mobile data usually survives, and stays off with "dropped" if not.
- While suspended nothing runs: no SMS notice, no web-app notifications (WhatsApp Web),
  no SSH; agents must use the inhibit (phone manual). A periodic wake (RTC alarm) is
  parked (TASKS).
- On USB power the phone never suspends by itself: the dev setup stays reachable.
- `make test`: the waiter with a made-up battery and USB port and the stand-in sudo
  (delay, battery vs USB, unplugged while dark, screen on again, inhibit, manual suspend
  while inhibited, the setting off, the user layer's override), then real suspends in the
  VM: woken over QMP it stays dark and locked and suspends again; on USB power it stays
  awake. Those are checked without sway: a VM suspend with the screen off unplugs and
  plugs the virtual monitor again, and virtio-gpu then sometimes hangs sway in the kernel
  for good (2026-12-03, `virtio_gpu_queue_fenced_ctrl_buffer`; the phone's panel isn't
  unplugged). Power after such a wake (screen on, PIN pad) is checked on the phone.

## Amendment 2026-12-03 (session 39): suspend polish (builder; owner's test day)

**Console flash at every suspend and resume** (owner: the panel showed the kernel's text
console for a moment). Cause, seen on the phone with logind at debug level: before each
suspend the kernel switches to its text console 63 and back after the resume
(`pm_prepare_console`; logind: `VT changed to 63`). fbcon draws
there, which lights the panel even though sway had it off, and logind pauses sway's
session meanwhile (`PauseDevice` for its DRM and input devices). Also each failed
suspend attempt flashed it (below: about once a minute after a USB unplug).
- **Fix:** `sleep-hook.sh pre` locks VT switching (`VT_LOCKSWITCH` on `/dev/tty0`) as its
  last step, `post` unlocks it first. With the lock the kernel's switch fails and it
  suspends without one (`vt_move_to_console` → `set_console` refuses; `pm_prepare_console`
  then does nothing). The text console itself stays: boot and shutdown messages, a
  panic (also DRM's panic screen, `CONFIG_DRM_PANIC`) and the dark-at-power-on bug are
  untouched, as the lock exists only between `pre` and `post`. A failed screen lock
  leaves VT switching unlocked (the lock comes after it). No fbcon unbind: smaller, and a
  panic during the session would still show.
- The VM's kernel doesn't make this switch even without the lock (virtio-gpu); there
  `make test` checks only that the lock and unlock run without an error.
- Seen on the phone after the fix (2026-12-03 21:04, auto-suspend and a Power wake): no
  `VT changed` from logind, no text on the panel (owner).

**Power had to be pressed twice** after an auto-suspend: the press that woke the phone
never reached sway (logind logged it; during the VT switch above sway's input devices
were paused, so the press was lost), and `power resumed` left the screen off. Seen on
the phone 2026-12-03 21:02: first press woke it, dark; second press 4 s later lit it.
- **Fix:** `phonectl power resumed` asks the kernel what woke the phone:
  `/sys/power/pm_wakeup_irq` (unreadable when no interrupt woke it), the IRQ's action
  name in `/sys/kernel/irq/N/actions`, against device.conf `power_key_irq` (OnePlus 6:
  `pm8941_pwrkey`; empty: any name with `pwrkey`, so the phone's own device.conf, which
  a sync never changes, works too). The Power key → screen on (the PIN pad); anything
  else → dark, and the phone suspends again after the delay. If Power's release does
  reach sway (with the VT fix it may), it finds the screen on within 2 s of the resume
  and does nothing (`just_resumed`, as before).
- Seen on the phone after the fix: one press, PIN pad, no text (owner); the Power wake
  showed `pm_wakeup_irq` 180 `pm8941_pwrkey` each time (19:09, 21:02, 21:05), a
  self-wake IRQ 143 `ipa` (below). RTC and charger wakes: not seen with it yet.
- `make test`: `power resumed` against a made-up `/sys` (Power's IRQ, another IRQ,
  none) and the release right after.

**After a USB unplug the phone could not suspend at all** (found while measuring): the
phone's dwc3 is not told when the cable goes, so the gadget stayed "connected" (`usb0`
kept its carrier) and every suspend aborted (`dwc3 … failed to enable ep0out`,
`platform_pm_suspend returns -11`). The waiter asked again every ~50 s, each try lit the
panel (the VT switch above), and the phone stayed awake. Rebinding the gadget's UDC by
hand fixed it at once. **Fix (OnePlus 6 overlay):** udev rule
`90-lpl-usb-unplug.rules`: when a USB power supply goes offline, `usb-gadget.sh
unplugged` rebinds the UDC (only while no USB power is online). Likely also the cause of
"USB network gone, replug doesn't help, a restart does" (TASKS): not checked.

**Self-wakes** (locked, dark, on battery, mobile data on: 7 resumes in 33 min on the
morning of 2026-12-03, about every 268 s in the afternoon; an hour asleep drew ~58 mA).
Found with the kernel's PM debug messages and a capture of `pm_wakeup_irq` at each resume
(19:27–21:08): one self-wake, `Triggering wakeup from IRQ 143` = `ipa`, the modem's data
path. A ping from the laptop to the phone's mobile IPv6 address while it slept woke it
the same way (IRQ 143, the first reply after 1 s). Wi-Fi leaves the network at every
suspend, so the open connections (the preloaded browser's included) move to mobile data
and whatever arrives there wakes the phone. Not modem firmware or a timer: no RTC alarm
was set, and the modem's own interrupts (glink) didn't wake it.
- **Fix (OnePlus 6 overlay):** udev rule `90-lpl-no-wake-on-mobile-data.rules` sets the
  IPA's `power/wakeup` to `disabled` (when the driver binds and at the boot's coldplug).
  Mobile data stays up while asleep; packets that arrive then wait or are lost, as on
  Wi-Fi. Power, the charger / USB and the RTC remain wakeup sources (other IRQs). A
  wanted wake on incoming data (calls, push) would need this back plus a reason.
- Checked on the phone with the setting written by hand (the rule matched in `udevadm
  test`): five pings to the mobile address while asleep went unanswered and didn't wake
  it. After a reboot (22:18) the rule had applied by itself (`disabled`).
- Before the fix, 19:25–21:03 (1 self-wake): 1836 → 1791 mAh in 98 min, about 28 mA.

## Amendment 2026-12-03 (session 41): PIN pad timeout (owner's test day)

**Problem:** a PIN pad left on screen (woken by Power, or `phonectl lock` with the screen
on) stayed lit for good, and the phone never suspended: autosuspend only counts while
the screen is off.

**Decision (owner):** shown with the screen on and no touch or key for
`lock_screen_timeout` seconds (device.conf; missing: 30; 0: never; the user layer may
override it; read each time), the screen goes off by the same path as a Power press
(`phonectl power blank`), so autosuspend then starts. Not during the first-start PIN
setup (ADR 0022).

**How (builder):** in lock.py, no new process. A GDK event handler sees every button
press, touch, key and scroll, whichever widget gets it; the 1 s clock tick compares the
monotonic time (not counting a suspend) with the last of them and runs `phonectl power
blank`. While the screen is off, during the first-start setup and while a PIN is being
checked the time keeps restarting, so it counts from the screen coming on. Logged in
`~/.cache/lpl-lock.log` ("no input for N s"). `make test`: the user layer's 3 s; taps
keep it on; off after it, autosuspend waiting; after Power it counts again; 0 stays on;
the first start's PIN pad stays on.

## Amendment 2026-12-03 (session 41): Sleep tile (owner's test day)

**Decision (owner):** a "Sleep" tile in quick settings: on = suspend when locked (as
since session 38), off = stay awake when locked (as before). It writes
`suspend_when_locked` in the user's `~/.config/lpl/device.conf`, so it survives reboots
(and a sync, which never touches the phone's `/etc/lpl/device.conf`); default on.

**How (builder):** `phonectl sleep on|off|status [--json]` (`on`, `delay`, `from`:
user / system / default); `power status` says where the setting comes from
(`suspend_when_locked_from`). `sleep on` while the screen is already off starts the
waiter; `off` stops it counting at its next look. `sleep` is in the default
`quick_tiles` (`wifi,bt,data,sleep,kbd`). Five tiles were wider than the phone's 432
logical px ("Bluetooth" the widest): the panel lays tiles out four to a row now.

## Note 2026-12-07: a failing automatic suspend is reported (owner; mechanism by the builder)

**Context:** after a USB drop the OnePlus 6's `dwc3` refused every suspend (`failed to
suspend: error -11`) until a restart. Nothing said so: the screen was dark, the waiter
asked again after each attempt and the battery drained.

**Decision (owner):** the phone never drains silently. **Detect and report only**: no
recovery action (no driver rebind, no new root path). Root cause and recovery are a later
task (TASKS).

**How:**
- `systemctl suspend` succeeds whether or not the phone then sleeps, and `sleep-hook.sh
  post` runs after a failed attempt too. What tells them apart is the kernel's
  `/sys/power/suspend_stats/success`, read before the waiter asks and after the attempt
  (`power resumed`, or the waiter after 60 s without a sign of one). Readable without
  root; `phone` can't read the journal.
- The reason comes from the same counters: the failing device, step and error, "programs
  did not freeze", "the suspend never started", `sudo`'s message if the request was
  refused, else none.
- Two failures in a row: a critical notification "Phone can't sleep" (once per streak),
  `suspend_failing` in `phonectl power status`. Any suspend that works (also a manual
  one) clears both. State in `$XDG_RUNTIME_DIR`, gone at a restart.
- The waiter keeps asking after each delay, as before.
