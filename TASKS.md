# TASKS

Simple backlog. Check items off; move detail into STATUS.md or an ADR when it matters.
Phases follow docs/CONTEXT.md → Roadmap.

## Phase 0 — UI in QEMU (amd64 VM)
- [x] Build the image (`make image`) and boot it (`make vm`)
- [x] `make test` green
- [x] Nav bar: verify click on swaybar blocks (all buttons work, session 4)
- [x] Nav bar: buttons across the full width (own bar, ADR 0017)
- [x] On-screen keyboard: wvkbd show/hide/toggle via `phonectl kbd`; hidden while a hardware keyboard is present (`phonectl watch`, `on-keyboard-connect`/`-disconnect` hooks)
- [x] Pin nav bar + keyboard to the built-in output (dock-mode groundwork; + main terminal, session 6)
- [ ] lisgd edge swipes → phonectl (needs a touch device: `make vm ARGS=--touch` needs QEMU ≥ 8; the CI runner has 10.2). Needs its own way to read the touchscreen: `phone` is not in `input` (ADR 0020)
- [x] App launcher popup (`phonectl app menu`) usable by touch: boxes, one tap (session 22; clicked in the VM)
- [x] Browser overlay: Firefox ESR (ADR 0010), `app_id=lpl-browser`, `phonectl browser toggle|open|window`
- [x] Browser: `phonectl browser status --json`
- [x] Browser: RAM measured on the phone (one page: about +540 MiB; first-boot checklist #25)
- [ ] Browser: CJK fonts (Chinese text shows as boxes; only DejaVu installed)
- [x] Audio: PipeWire + WirePlumber + pipewire-pulse (ADR 0026, proposed; session 47): browser sound, mics, speaker / headphones on the jack, `phonectl volume` through wpctl, volume keys, mic-in-use dot; VM has an HDA card for `make test`
  - [ ] OnePlus 6: **while anything is in the jack the bottom mic (default) records pure zeros**; top mic fine; back after unplugging (2026-12-06). Codec / jack handling? Until fixed: record from the top mic with headphones in. Maybe a WirePlumber rule: top mic as default while the jack is in
  - [ ] OnePlus 6: **the headset's mic records nothing** (owner's headset, 2026-12-06; `Headset Mic Jack` stays off). Try another headset (CTIA / OMTP), read the WCD934x MBHC messages in `dmesg`
  - [x] OnePlus 6: **HiFi lost after a restart, only "Voice Call" (the earpiece)** (owner + on-phone agent, 2026-12-07): the stored mixer state put all three WCD934x capture channels on AIF1 at the next boot; the top / headset mic DSP ports failed and PipeWire dropped HiFi. Fixed (2026-12-08, ADR 0026 note): no saved mixer state on the OnePlus 6 (`alsactl init` instead of restore, nothing stored), `voice_call_only` in `phonectl volume --json`, the phone manual says what to do. On the phone (2026-12-08, `cabebfa` + this change synced): HiFi after a restart (no state stored, no DSP errors), speaker and headphones heard, the jack switching both ways, HiFi and the speaker after a 30 s RTC suspend, browser sound (owner); `voice_call_only` false there, true against stand-ins (`make test`)
  - [ ] Upstream (the upstream reports in the planning handoff, "Later"): report the WCD934x capture-link quirk (`slim_tx_mixer_get` returns the channel's value for every AIF; a later AIF's "on" is a no-op), with the `alsactl` restore case; check WCD9335's same code. The bad state, `amixer` dump, ACP debug log and kernel logs: `out/phone-notes/hifi-2026-12-08/` (laptop, git-ignored)
  - [x] OnePlus 6: locked idle drain with PipeWire: **~25 mA** over 66 min, one suspend, only Power woke it (vs ~31 mA without, session 46 soak; 2026-12-06)
  - [ ] Battery measurements: the gauge's `charge_now` is wrong while it says "Full" after an unplug (3190 of 2987 mAh): start a drain reading only once `status` is "Discharging"
  - [ ] OnePlus 6: **speaker garbled and noisy after a resume, seen once** (2026-12-06: 60 s asleep, woken by Power, a browser stream left open over the sleep; clean again once the tab was closed). Not reproduced in 3 RTC suspends. Next time, before closing anything: the time, `wpctl status`, `/proc/asound/card0/pcm2p/sub0/hw_params`, `journalctl -k --since` the wake; then try `pw-cli send-command <speaker id> Suspend '{}'` (reopens the device). If it comes back: reopen running ALSA nodes in `phonectl power resumed`
  - [ ] Is the low end of the volume audible on the speaker (soft volume over the amp's fixed 16 dB)? Owner, by ear
  - [ ] No feedback when a volume key is pressed (nothing on screen); a short notification or the panel's slider?
  - [ ] The mic-in-use dot isn't seen while locked (the PIN pad covers the status bar)
  - [ ] Realtime priority for PipeWire (RTKit or the `pipewire` group) only if sound breaks up under load (ADR 0026)
- [ ] Browser: site isolation as a per-device setting (on for ≥ 4 GB RAM, e.g. OnePlus 6; off only on 2–3 GB phones) — OnePlus 6 file drafted (`lpl-device.js`), load order to check on the device
- [x] Notifications: mako + `phonectl notify` (+ `list`, `dismiss`)
- [x] Lock screen + `phonectl lock`: own PIN pad on gtk-session-lock, PAM, rate limit, fail closed (ADR 0012)
- [ ] Lock screen: nav bar/gesture entry, lock on idle
- [x] SSH keys only; lock screen failures persist across locker restarts (pam_faillock, ADR 0012)
- [x] Lock after reboot: `lock_on_start` in device.conf, device images start at the PIN pad (ADR 0014)
- [x] Lock on start: nav bar hidden until the lock holds; fail-closed smoke check (session 11)
- [ ] Phase 2: full-disk encryption with a touch passphrase at boot (unl0kr), ADR 0014 note
- [x] `phonectl display` + `on-display-connect`/`-disconnect` hooks; tested with the 2nd virtual output (`tests/vm-hotplug.py`); connect hook also at startup (docked before boot)
- [ ] `phonectl mode phone|desk` profiles (desk = placeholder until dock mode)
- [x] wayvnc in the image (remote view, demos, 2nd-screen testing): `phonectl vnc`, localhost + SSH forward (ADR 0015, session 14)
- [x] wayvnc only in dev images (VMs, OnePlus 6 first-boot); user image: `sudo apt install wayvnc` (ADR 0015 accepted, session 15)
- [x] VNC stops on lock (`vnc_while_locked=no`); VNC keys while locked reach only the PIN pad (smoke-tested, session 15)
- [ ] Test mouse/touch input over VNC while locked (pointer events reach only the PIN pad; smoke check)
- [x] ARM64 recipe + boot test in qemu-system-aarch64 (`make image-arm64`, `make test-arm64`; session 9)

## Phase 1–2 — OnePlus 6
- [x] Buy OnePlus 6 (128 GB / 8 GB RAM), unlock bootloader (unlocked 2026-11-27)
- [x] Flash stock Mobian once as a hardware baseline (2026-11-28: boots to Phosh, Wi-Fi + Bluetooth up; runbook)
- [x] Device recipe `image/devices/oneplus-enchilada/` using Mobian's SDM845 kernel (builds, session 12)
- [x] ADR 0013: Mobian apt repo for device packages (pinning, keyring, services)
- [x] ADR 0013 phase-1 plan: bring-up with `sdm845-support` as-is, then trim (session 11)
- [x] Device recipe: bring-up image (`sdm845-support`), Mobian suite trixie, flashing layout (boot.img + userdata), `make image-oneplus6[-firstboot]`, `make check-oneplus6` (+ weekly CI)
- [x] SSH over USB on first boot (gadget + networkd, 10.66.0.1; VM-tested with dummy_hcd)
- [x] Runbook `docs/flashing-oneplus6.md` (backup, test boot, flash, recovery; img2simg + platform-tools fallbacks) and `docs/first-boot-checklist.md`
- [x] fastboot + adb on the dev host
- [x] Wi-Fi on the bring-up image: iwd (own DHCP) + wireless-regdb, NetworkManager masked; `phonectl wifi` (VM-tested with mac80211_hwsim, session 13)
- [x] iwd in all images; `make test` scans/connects/gets DHCP on mac80211_hwsim; `phonectl wifi connect` saves the passphrase in iwd's .psk via sudo, never on a command line (session 14)
- [x] OnePlus 6 audio UCM: Mobian's `alsa-ucm-conf` pinned at 600 (6th Mobian package) + `alsa-utils` (session 13)
- [x] CI: manual `arm64.yml` runs also build/check the first-boot image (input `firstboot`, default true); scheduled runs only the locked one (owner, session 16)
- [x] Back up the unique partitions (2026-11-27, 110 ok, `~/lpl-backups/`)
- [x] Compare our boot image with Mobian's; panel driver + busybox in the initrd; header, DTB ID and initrd checks (session 17)
- [x] Phone tests (owner, 2026-11-28): `fastboot boot` shows nothing on this phone; our 2026-11-27 boot died before systemd; Mobian's weekly (forky, kernel 6.12.90) boots with Wi-Fi + BT
- [x] Pin the kernel to 6.12.90-1 from Mobian `trixie` (ADR 0013), check it in `check-oneplus6`, list the differences to Mobian's image (session 18)
- [x] Owner: reference saved from the running Mobian (2026-11-28)
- [x] First boot of our image on the phone (owner, 2026-11-28): arm64 run green, flash, boots
- [x] SSH over USB: `usb-gadget.sh` releases the built-in `g_ether` (worked live 2026-11-28; VM test)
- [x] SSH over USB on a freshly flashed image (2026-11-28, `1008c2d`)
- [x] First boot: `droid-juicer` waits for udev (`udevadm settle`); it lost the race and left a dark screen (2026-11-28)
- [x] First-boot checklist on the phone, except rotation/DPI (2026-11-28)
- [x] Time zone in the image: the build machine's, `phonectl timezone` (ADR 0019)
- [x] `droid-juicer` fix: first boot worked (2026-11-28, 6.12.117 test image)
- [x] Test kernel 6.12.117 on the phone: boots, but constant UFS errors; pin stays (ADR 0013)
- [x] A newer kernel without the UFS errors: `linux-image-6.18-sdm845` 6.18.61-1
  - [x] Test on a test branch (2026-11-29): no UFS errors in a short run; runbook
  - [x] Soak passed (owner, 2026-11-30): 3 boots, about a day, no storage errors; standby drain about as 6.12
  - [x] Owner: move to 6.18 (ADR 0013, 2026-11-30); on `main`
  - [x] Flash the first 6.18 image from `main` (`81574fb`, 2026-11-30): first boot clean with the `droid-juicer` `vfat` drop-in; checks in the runbook
  - [x] Workaround for the missing sound card (owner, 2026-11-30, ADR 0013): `lpl-adsp-link.service`, enabled in the OnePlus 6 images and on the phone
  - [ ] **Bug (root cause open): 6.18, the audio DSP is sometimes up without its QRTR services → no sound card** (`cat /proc/asound/cards`: no soundcards)
    - 3 of 29 boots (29 Nov 23:35, 30 Nov 09:04 and once in the reboot test). Re-connecting the DSP's channel brings the card at once; restarting `pd-mapper` doesn't
    - [ ] After boots, see whether the workaround acted: `ssh root@10.66.0.1 journalctl -b -u lpl-adsp-link`. It has not yet met a failed boot by itself (note the first one: did the card come?)
    - [ ] Cause: trace a failed boot (does the DSP's first packet arrive? does our reply go out?); the first theory (packet lost before the driver is ready) looks wrong
    - [ ] The trim step must keep `qrtr-tools` (`qrtr-lookup`)
    - Logs on the laptop: `~/lpl-firstboot/sound-2026-11-30/` (`boot07` failed, `boot07-after-ipcrtr-rebind.txt`, traces in `boot09`-`boot23`)
  - [x] 6.18: suspend works (owner, 2026-11-30, from the panel, checked by ping)
  - [x] 6.18: battery drain over a clean night (the one measured had a restart in it), and while suspended (6.18.61: ~28 mA suspended, session 39; **6.18.65: ~31 mA over 12.5 h locked with data + Wi-Fi on, no self-wake**, session 46 soak)
  - [x] **Found on the 6.18.65 flash, fixed (session 46, `fa4cd1e`): no suspend when unplugged at 100 %.** The gauge (`bq27411`) says `Full` for minutes after an unplug while the charger says `online=0`; `phonectl` took that as external power. Now a charger's `online` decides. On the phone (sync): suspended 31 s after blanking, woken by Power (`pm8941_pwrkey`), no flash
  - [ ] `make sync TARGET=phone` replaces `phonectl`, but a suspend waiter already running (the screen was off) keeps the old code until the screen comes on: after a sync that changes it, switch the screen on and off once (or make the sync do it)
  - [ ] 6.18: a reboot with Wi-Fi on takes about 40 s and logs `mac80211` warnings (modem DSP stops before `ath10k`)
  - [ ] Owner: file the two Mobian reports (ready to paste, 2026-11-30): [6.12.117 UFS errors](docs/notes/mobian-kernel-6.12.117-storage-errors.md), [6.18.61 no sound card](docs/notes/mobian-kernel-6.18.61-no-sound-card.md)
- **UI/UX round 1 (owner feedback from the phone, session 19)** — one group at a time, owner checks each on the phone
  - [x] A. Layout (ADR 0017): status bar in the notch area, nav bar at the very bottom, keyboard above it, browser resizes — checked by the owner on the phone (2026-11-28; bar height 32 fits)
  - [x] B. Nav bar feel: press flash; `browser_preload` (yes on the OnePlus 6) with busy indicator on ⊕; ◀ ▶ ⌂ ☰ leave the browser overlay for the terminal; closing the browser returns there; no Firefox crash reporter — checked by the owner on the phone (2026-11-28)
  - [x] C. Power and lock (ADR 0018): short press = screen off + lock (suspend later), long press as is; always lock before suspend (`lpl-sleep.service`); the lock ignores input while the screen is off — checked by the owner on the phone (2026-11-28)
  - [ ] **Bug: dark screen at power-on** (workaround: press Power twice). What we know:
    - Seen once on a real power-on (owner, 2026-11-28): powered off and on, nothing on the screen, not even the Linux boot messages, so it looked stuck. The system had booted (15.5 s); pressing Power showed the lock screen (twice: off, then on). Boot messages were visible on the next boot
    - Maybe related (same day): after `swaymsg output DSI-1 power off`, `power on` left the panel dark (sway and sysfs said on, one failed page flip); a second off/on plus writing the backlight brightness lit it. Which of the two did it is unknown; not reproduced after 5 s or 2 min off
    - Tried: one screen off/on once the PIN pad is up (`screen_cycle_on_start`). Seen working on one power-on (2026-11-29), but on a later boot it left the display driver failing on every frame (lag, pink shifted picture), so it was removed (ADR 0018). It could never help the boot messages
    - Cause unknown; no logs of the dark boot (lost at the reflash). Next time, before pressing Power, save over USB: `journalctl -b`, the DSI connector's `enabled` / `dpms` in `/sys/class/drm/`, and the backlight brightness
    - Owner wants boot messages or a progress sign, so the phone never looks bricked
  - [ ] Pink first frame sometimes on waking, one failed page flip per wake (owner: ok for now). Watch for lag after a long screen-off (`ctl start` errors in `dmesg`); if it happens, switch the screen off by brightness 0 instead of output off
  - [x] D. System (ADR 0019): persistent bash history; SSH host keys made on the first boot; time zone from the build machine / `phonectl timezone` — checked on the phone (2026-11-29)
- [ ] **Bug: the on-screen keyboard sometimes stops typing** (owner: twice, 2026-11-29 evening and night)
  - Cause unknown. The journal and session logs saved on 2026-11-30 show no wvkbd error (`~/lpl-firstboot/preflash-2026-11-30/`, kept on the laptop)
  - Next time, **before restarting anything**: `phonectl debug snapshot` (the one-line command is in the phone manual, "Logs and debugging"); note the time and what still worked (nav bar? taps in the browser?)
  - To rule out with it: Ctr left on (screenshot), focus not on the terminal (seats, tree), tmux copy mode or Ctrl+S (tmux.txt), wvkbd hung or its socket backed up, touch left disabled / `lpl-screen-off` flag
  - **2026-12-03 (owner's test day), one pane only:** overnight on the charger (so no suspend), an idle bash prompt in the first tmux window: letters did nothing, Ctrl+C and Ctrl+D got through (Ctrl+D closed the shell). A new tmux window from the launcher typed fine, so the keyboard, the focus and foot were ok; only that pane was stuck. Not looked at before it closed
    - [x] `phonectl debug snapshot` now has per-pane state (session 41): `tmux.txt`: `pane_in_mode`, `pane_input_off`, `pane_synchronized` / `synchronize-panes`, the client's `client_key_table`, `stty -a` of each pane's tty, the tty's processes (`ps`: pgid, tpgid, stat with `+` = foreground, wchan) and the pane process's `State` / signal masks; as root `kernel-stacks.txt` adds foot, the tmux server and every process on the phone user's ptys
    - Next time: **leave the pane open**, take the snapshot, then try Ctrl+Q in it (and say whether that helped). One guess to check: output stopped by XOFF (a stray Ctrl+S; `ixon` is on): input still arrives (Ctrl+C is the tty's own signal, Ctrl+D bash reads), but bash can't echo the letters; bash's wchan / kernel stack would then show it waiting in a tty write. Others: a mode or key table (`in_mode`, `key_table`), `input_off`
- **UI fix round (session 22)** — on the phone, owner to check
  - [x] Terminal has the keyboard focus whenever it is shown
  - [x] No new terminal after closing all of them: ⌂ ☰ `app open` start it again
  - [x] Launcher: finger-sized boxes, ☰ toggles
  - [x] On-screen keyboard: Ctrl + `+` (layers `fullwide,special`)
  - [x] `phonectl font`
  - [x] Owner check on the phone ("all cool", 2026-11-29)
  - [x] `phonectl reload` switches the screen on while it is off (seen on the phone at a sync); the lock then ignores input until Power is pressed twice (session 36, round 2 A)
  - [x] UTF-8 locale for the session (`C.UTF-8` unless configured; follow-up)
  - [x] Launcher's browser entry opens the overlay; foot keeps the system defaults (follow-up)
  - [x] The locale applies on the phone (new session at the 2026-11-29 23:35 restart)
  - [x] Keyboard: `!` `?` instead of `¡` `¿` on the symbol pages (owner, 2026-12-01): already there, ⇧ 1 and ⇧ . on both layers (wvkbd 0.15 source, session 37; smoke check, README). The Ctrl / Alt items: parked, see "After launch"
- [ ] **UI/UX round 2 (owner's test days, from 2026-11-30)**
  - [x] After unlock the terminal has no keyboard focus (must tap it first), if it had it before locking (owner, 2026-12-01; session-22 focus fix misses the unlock path). Cause: a tap on the PIN pad left sway's focus on the workspace (sway 1.10; a keyboard-only unlock kept it); lock.py focuses the workspace's last window after the unlock (session 36)
  - Source: owner's notes + the on-phone agent's observation log of 2026-12-02 (private, laptop `out/phone-notes/phone-log.md`, backup in `~/lpl-backups/`; not for git: contains addresses and a personal timeline). IDs below (P1, C1, …) are the log's
  - **A. Quick fixes (session 36: built, `make test` green, synced to the phone; owner checked focus, dark sync, font)**
    - [x] Focus after unlock (above); `phonectl reload` / sync must not switch the screen on while it is off (line above in UI fix round): `phonectl power` writes `~/.cache/lpl-screen.conf`, which the sway config includes last
    - [x] Font: `phonectl font get` says `size: 11` but `font: monospace:size=9` (D6) — one source of truth (`font` is now what the terminal is started with); `user import` applies the font to open terminals
    - [x] SSH locale warnings: sshd doesn't accept `LANG`/`LC_*` (image: Debian's `AcceptEnv` line commented out, `COLORTERM NO_COLOR` in `lpl.conf`; `/etc/default/locale` `LANG=C.UTF-8`). A running phone needs both by hand (the sync doesn't touch them)
    - [x] `phonectl data status`: `why` is `null` after the user switched data off → `"switched off"` (M4)
    - [x] `phonectl modem status`: `sim-pin2` is reported as `sim_lock` while the SIM works (M1); only `sim-pin`/`sim-puk` count as locked (check "SIM locked" can't fire on pin2)
    - [x] `bars.py` keeps updating while the screen is off (C2): pause while blanked (inotify on the screen-off flag; a tick and a status call at wake)
    - [x] Browser: re-preloads 2–3 min after the user closed it (C1). Planning chat's decision: closed stays closed until ⊕ (or the next session start). The trigger was **not found** (no code path; not reproduced in the VM in 5 min): every start is now logged with verb and caller in `~/.cache/lpl-browser.log`; if it comes back, look there
    - [x] `phonectl battery [--json]` (P8): percent, current, voltage, W, average from `charge_now` deltas (`current_now` is a short-window value, P7), time left
    - [x] sway: `xwayland disable` (D3, error at every start); session start logs the wall-clock time to sway.log (D5: sway/wlroots lines are time since session start)
    - [x] `claude-code.md` (phone manual): an open Claude Code session sends a TCP keepalive every 1 s on idle sockets, keeping LTE out of idle: ~80 mA extra standby on mobile data (P2, measured); close it when not needed. Owner: report upstream
    - [x] Architecture map snapshot label (still "session 32")
    - [ ] Owner: report Claude Code's 1 s TCP keepalive upstream (P2)
    - [ ] On the phone, later: a closed browser stays closed for an hour; if it comes back, `~/.cache/lpl-browser.log` says who started it. bars.py CPU while dark (the agent's C2 measurement again)
  - **B. Suspend when locked (Opus, ADR: amends 0018)** — the phone never suspends when locked (P1): standby 155 mA data on / 75 mA data off → 19–39 h. Floor without suspend ~50 mA
    - [x] Measure first (session 38, unplugged, data on, Wi-Fi SSH): **~35 mA suspended** (22.5 min, 2905 → 2892 mAh) vs 155 mA awake; Power wake: PIN pad, data still up, Wi-Fi back in 6 s; an SMS sent while asleep saved + "New SMS" at the resume. A first try woke by itself after 14 min (network detach, no wakeup source counted; data "dropped"). ADR 0018 amendment
    - [x] Suspend automatically when locked + screen off 30 s, **on battery only** (`suspend_when_locked`, `suspend_delay`; user override), again after a wake with the screen off; `phonectl power inhibit [--why TEXT] -- CMD` (own flock files, logind's need polkit); SMS watcher looks after a resume (session 38, ADR 0018 amendment)
    - [x] On the phone (session 38, 2026-12-03, synced, over Wi-Fi SSH): suspended 31 s after `power blank` on battery (defaults, no keys in its device.conf); woken by the RTC it stayed dark + locked and suspended again; `phonectl power button` (Power's path) then switched DSI-1 on with no DPU errors and sway answering
    - [x] Owner's test day (2026-12-03): self-wakes every 3-7 min (~58 mA asleep), a text console flash at every suspend / resume, Power pressed twice after an auto-suspend → session 39, ADR 0018 notes:
      - [x] Self-wakes: mobile data packets woke it (IPA, IRQ 143; a ping to the mobile address too) → IPA `power/wakeup` disabled (udev rule, OnePlus 6)
      - [x] Console flash: the kernel's VT switch to console 63 at suspend → VT switching locked while asleep (`sleep-hook.sh`)
      - [x] Power twice: the waking press got lost → `power resumed` switches the screen on when `pm_wakeup_irq` is the Power key (`power_key_irq`)
      - [x] Found: after a USB unplug no suspend at all (dwc3 kept the old connection, a failed try every ~50 s) → gadget reset on unplug (udev rule, OnePlus 6)
      - [x] After a reboot (22:17): both udev rules applied by themselves (IPA wakeup disabled; unplug → `usb0` lost carrier); boot and shutdown messages showed (owner)
      - [ ] Not tested: a kernel panic during a session still shows (expected: the VT lock exists only while asleep)
      - [x] Mobile data dropped during the locked hour: the network detached the bearer (`detach-with-reattach-lte-nw-detach`; also 3 times on 12-02, IPA wake on) → `lpl-mobile-data` reconnects after a drop (5, 15, 30, 60 s, then every 2 min; ADR 0023 amended, session 40). On the phone: a forced drop was back in 5 s, IPv4 + IPv6 traffic over it
      - [ ] Watch a real network detach reconnect by itself (`journalctl -t lpl-modem | grep 'on again'`), and whether detaches get more frequent with IPA wake off
    - [x] Owner's test day (2026-12-03), UI items → session 41 (VM-tested; synced to the phone, owner to check):
      - [x] After the first launcher Shell no more shells opened → manifest `instances = "single" | "multi"` (default single), shell multi; ⌂ = `app open shell --focus`
      - [x] PIN pad left on screen stays lit, so no suspend → `lock_screen_timeout=30` (device.conf, user override, 0 = never): no touch or key → `phonectl power blank`; not during the first-start PIN (ADR 0018 amended)
      - [x] Found on the way: the PIN pad died at the 12th digit (dots wider than the lock surface, a Wayland protocol error); the dots ellipsize now
      - [x] "Sleep" tile: suspend when locked on / off, per user (`phonectl sleep on|off|status`, writes `suspend_when_locked` in `~/.config/lpl/device.conf`); default `quick_tiles` has `sleep`; tiles four to a row (five were wider than the phone)
      - [x] On the phone (session 41, owner's go, over Wi-Fi): synced; `sleep` added to `quick_tiles=` in its `/etc/lpl/device.conf` by hand (the sync never touches it; old copy in the sync backup's `extra/`)
      - [ ] Owner, on the phone: the five tiles (4 + 1 rows) fit, the Sleep tile switches (and stays after a reboot), the PIN pad goes dark after 30 s untouched (from the first lock after an unlock: the PIN pad running at the sync was the old one), Shell twice → two windows, ⌂ back to the first shell
    - [x] `make test`, VM only: the two real-suspend checks failed in 2 of 3 runs of session 41 (0 of 1 on `dfbc70e`): the VM's virtio-gpu stuck in the kernel (`virtio_gpu_queue_fenced_ctrl_buffer`, session 38's hang), so the next suspend couldn't freeze the session and never started. **Cause (session 42):** a full suspend resets the VM's virtio-gpu, and the guest's driver (6.12) has no freeze / restore, so its queues aren't set up again; commands after it go unanswered and a later modeset blocks for good once the queue is full. Not the order or the extra screen cycles as such: the suspend tail alone, on a fresh VM, hung after its first screen-on that followed suspends (twice). **Fix (test only):** the suspend checks run with `pm_test=freezer` (the whole suspend path up to the devices, then a 5 s wait in the kernel); 4/4 tail rounds green, and the suspend checks passed in every full run since (run 4 failed only on "modem: nftables stop", below). CI (QEMU 8.2) never hit it; this laptop has QEMU 6.2
    - [ ] Not checked in the VM any more: the devices' suspend / resume and a wake from S3 (QMP). The phone is the real check; if a VM check of it is wanted, a separate target with a QEMU / guest kernel whose virtio-gpu survives S3
    - [ ] Wake on SMS: the modem's QRTR channel (`4080000.remoteproc:glink-edge.IPCRTR…/power/wakeup`) can wake but is disabled; its glink interrupt fired every ~11 s during a 22 min sleep with no SMS, so enabling it would hardly let the phone sleep. Needs ModemManager to quiet indications while suspended, then measuring. Not enabled (session 38)
    - [ ] Try the `schedutil` governor instead of `ondemand` (C5), measured, as a separate commit
  - [x] **C. Keyboard**, reduced by the owner (2026-12-02) to plain `!` `?`: no layer change or build needed, they are ⇧ 1 / ⇧ . (session 37). The rest is parked until after launch (below)
  - [ ] **Parked (owner, 2026-12-02): periodic wake every N min while suspended** (RTC alarm) for web-app notifications (WhatsApp Web). Reconsider together with how WhatsApp is used (e.g. a terminal client like nchat) and wake on SMS (above)
  - **D. USB network drop (Opus)**: about 10 min after boot, nothing logged, replug doesn't help, restart does (USB bug below). **Cause found and fixed in session 43: USB 2 LPM** (not the unplug bug of session 39); both 1 h runs passed
  - Not ours / just watch: page-flip failures without visible effect (D1), touch lag message (D2), idle Claude TUI redraws (C3), D-Bus load from the agent's own polling (C4), `napi/dummy` (C6); user app `phoneinfo` refreshes every 5 s even hidden (C7, user layer)
- [ ] **CrashDump Mode** (Qualcomm), cause unknown — track how often; investigate only if it recurs (owner, 2026-11-30). Count: 4 → **it recurs: crash log at the next flash**
  - 2026-12-05 09:37:31, 6.18.61 (session 43): during a `systemctl reboot` over SSH (Wi-Fi), phone on the laptop's USB, up 1 day 1.5 h; `05c6:900e` 10 s after the command. Journal ends 40 ms after "System is rebooting" (a clean reboot logs on to "Journal stopped"); pstore empty (the only record is from 2026-12-03 22:17). That boot had had a `dwc3` unbind / bind (the USB test, 20:19 the evening before); not known whether that matters. The next boot (new `boot_a` with the LPM DTB) was fine after Power alone. Logs `out/phone-notes/crashdump-20261205-0937/`
  - 2026-11-28, 6.12.90: during a `systemctl reboot`; logs `~/lpl-firstboot/crash-2026-11-28/`
  - 2026-11-30, 6.18.61: about 26 s into a boot (the 24th of a reboot test; temporary kernel probes active, not ruled out; the sound workaround couldn't act yet). Journal ends at 14.5 s, pstore empty; logs `~/lpl-firstboot/sound-2026-11-30/crash-boot24/`
  - 2026-11-30 between 19:25 and 19:37, 6.18.61: while running, about 7 h up (Firefox with tabs incl. WhatsApp Web; on-phone Claude Code; ModemManager installed by hand at 15:51; sync at 17:31). Journal ends 19:14 (lines lost, or nothing logged after: the phone often logs nothing for half an hour), pstore empty; one crash, no boot loop. Session 27; logs `~/lpl-debug-20261130-193925/`
  - Set up: `panic=-1`, `panic_on_oops=1`, `qcom_scm download_mode=off`, `qcom_wdt` inactive
  - [x] **Test (owner's OK, session 27, 20:06): a Linux panic (`echo c > /proc/sysrq-trigger`) does *not* end in CrashDump**: normal restart, up again after about 35 s (`androidboot.startupmode=pon1`). So the three CrashDumps came from outside Linux's panic path: most likely a hang caught by a watchdog below Linux, or a firmware fault. Logs `~/lpl-debug-20261130-193925/crashtest/`
  - [x] journald syncs every 30 s (`journald.conf.d/lpl.conf`, all images; on the phone since 19:59). In the test a line from 43 s before the panic survived, one from 3 s before didn't; the last line saved was 23 s before it
  - **What to capture next time** (in this order): `lsusb` on the laptop before touching it (`05c6:900e` = CrashDump); the time and what the phone did; recover with Power alone, USB plugged in; then the session-27 capture **plus `ls -laR /var/lib/systemd/pstore/ /sys/fs/pstore` and the files in them** (systemd-pstore is enabled and moves the records out of `/sys/fs/pstore` early in the boot, so look there; the session-27 captures only listed `/sys/fs/pstore`) (boot list, `journalctl -b -1..-4`, state, apt history, `~/.cache/sway.log.1`, last files written before the crash: `find / -xdev -newermt …`)
  - [x] **`ramoops` region for pstore (session 33): already there, nothing to build.** The shipped DTB (6.18.61-1, `sdm845-oneplus-enchilada`, checked with `dtc` on the DTB in the boot image) has `ramoops@ac300000`: 4 MiB at 0xac300000, `record-size` / `console-size` / `ftrace-size` 256 KiB, `pmsg-size` 2 MiB, `ecc-size` 16. The phone's logs show it: `OF: reserved mem: 0xac300000..0xac6fffff … ramoops@ac300000`, `ramoops: using 0x400000@0xac300000, ecc: 16`, `printk: legacy console [ramoops-1] enabled`, `Registered ramoops as persistent store backend` (`~/lpl-firstboot/dmesg.txt`, `~/lpl-debug-20261130-193925/phone-first/10-dmesg-b0.txt`). `check-oneplus6` now checks it (node, size, console record). No DTB patch, no ADR.
  - [x] **pstore works for a Linux panic, not across CrashDump** (owner, 2026-12-01): the 20:06 files of the session-27 panic test are in `/var/lib/systemd/pstore/` (`systemd-pstore` had moved them; the capture only listed `/sys/fs/pstore`). The boot after CrashDump #3 (19:43) found pstore empty → **the CrashDump path wipes ramoops**, so pstore won't show the next one
  - [x] **netconsole, built (session 45; dev images only, off by default):** kernel log over the USB network to the laptop as it is printed. Phone (as root): `/usr/share/lpl/netconsole.sh on` (saved in `device.conf`, on again at every boot); laptop: `make netconsole` → `out/netconsole/`. While on, the USB gadget stays up at shutdown. Not in release images (`release.sh`, `check-oneplus6`). Runbook: `docs/flashing-oneplus6.md` "netconsole". Tested in the VM (`tests/netconsole.sh`), not on the phone
  - [x] **netconsole on the phone (session 46, 2026-12-05):** on since the `7f03e71` flash (`netconsole=on` in its `device.conf`), lines on the laptop within milliseconds; UDP 6666 gets through the laptop's UFW as it is (unicast and broadcast, tested before the flash). A restart came through whole: the shutdown down to `reboot: Restarting system`, then the next boot from about 18 s (when `usb0` is up)
  - [ ] **Keep it on, `make netconsole` running on the laptop, through the next reboots:** the next CrashDump's last kernel lines go into this item. **USB only:** on battery (unplugged) nothing is sent, so a crash while unplugged (overnight) is not caught; it picks up at the next plug or boot
  - Not now (owner): RAM dump to the laptop while in CrashDump. Also possible: a serial console (hardware)
- [x] **USB network to the laptop flaky** (session 27, 2026-11-30): a drop at 19:51 with the phone's controller still `configured` and no event after a replug; after the next restart the laptop's enumeration failed (`string descriptor 0 read error: -110`, `cdc_ether` probe error -32). Earlier replugs worked (sessions 18, 20). Next time: laptop `journalctl -k`, phone `dmesg` + `/sys/class/udc/*/state`, try another cable / port before blaming the gadget
  - Again 2026-12-01 (session 34, fresh `227fcf5` image, about 10 min after a boot, phone idle): before the flash too (the phone up 1 day, `configured`, the laptop saw nothing). Then the laptop logged `usb 1-9: USB disconnect` at 23:21:16, nothing on the phone (no kernel or journal line); the phone stayed `configured` and `online` (charging) through an unplug + replug at the phone end, and the laptop saw **no USB event at all** on the replug. A restart (over Wi-Fi) brought it back at once. Same cable and port as before
  - [x] **Cause (session 43, 2026-12-04): USB 2 hardware LPM (L1).** The gadget offered it (`bcdUSB 2.01`), the laptop's xHCI used it, and the phone's dwc3 got stuck in `Sleep` / `Early Suspend` without an interrupt (three captures, debugfs `link_state` + regdump). Recovery: `soft_connect` and a configfs UDC rebind don't help; **a `dwc3` unbind / bind does** (README). Test: LPM off at the laptop (`usbcore` quirk `1d6b:0104:k`, owner) → 1 h on the cable, link `On` throughout. Ruled out: laptop autosuspend, the phone's runtime PM, the unplug rule, the charger
  - [x] **Fix (owner chose the phone's DTB):** `snps,usb2-gadget-lpm-disable` added to the kernel package's DTB by `dtb-quirks.py`, at every kernel install (`zy-lpl-dtb`, before `zz-qcom-bootimg`) and in `bootimg.sh`; `check-oneplus6` checks it (`d84116b`, ADR 0013 note). On the phone since 2026-12-05 09:39 (deployed like a kernel upgrade, `boot_a` checked; laptop quirk off; the laptop now sees `bcdUSB 2.00`, no LPM). The 1 Dec images fail the new checks: the next flash needs a new build
  - [x] **Done when: 1 h idle on the cable after a boot, twice.** **Run 1 passed** (2026-12-05 09:43–10:48, session 43): laptop 776 samples, phone present, ping every time, `bcdUSB 2.00`, no LPM, no USB event in the laptop's kernel log; phone 390 samples, link `On`, `configured`, carrier 1 throughout. **Run 2 passed** (11:03–12:08 after a clean reboot): same numbers (776 / 390 samples), no drop, no USB event
- **USB stuck after a drop: suspend failed silently** (2026-12-07, `cabebfa` release flash; logs `out/phone-notes/usb-stuck-2026-12-07/`, private): 1 s after the first `phonectl data on` (LTE bearer up, USB plugged in) the laptop logged `usb1-port9: disabled by hub (EMI?)`, a re-enumeration, the same again, then `unable to enumerate USB device`. On the phone `usb0` lost carrier; from then on dwc3 said `failed to enable ep0out` at the unplug (the unplug rule's rebind) and at every suspend, and **every suspend failed** (`dwc3 a600000.usb: PM: failed to suspend: error -11`, `systemd-suspend.service` failed, system `degraded`): the screen went dark and one Power press "woke" it, but it never slept. A rebind by hand didn't help; a restart fixed the phone; that laptop port still couldn't enumerate it after the restart, another port could. `data on` with USB in again, other port: no drop. Two parts:
  - [x] **(a) Make it visible** (owner, 2026-12-07; ADR 0018 note): after two failed automatic suspends in a row a "Phone can't sleep" notification with the kernel's reason (once per streak), `suspend_failing` in `phonectl power status [--json]`, a line per failure in `~/.cache/lpl-autosuspend.log`; a good suspend clears it. Detect and report only. VM-tested with a faked failing suspend. Not on the phone yet (next flash or sync)
  - [ ] **(b) Root cause + recovery** (later; Opus, with the owner): laptop port / cable / phone controller. The laptop's distro and kernel may be the cause. Logs `out/phone-notes/usb-stuck-2026-12-07/`
    - [ ] Does **unplugging** USB clear the stuck controller (the unplug reset, `90-lpl-usb-unplug.rules`, session 39) or only a restart? One data point from 2026-12-07 says no: the cable was unplugged before the first suspend try, the reset ran (`failed to enable ep0out` at that moment) and every suspend still failed. **Next time:** unplug first, then lock and check that the phone suspends (`journalctl -k`: `PM: suspend entry` / `exit` with no `dwc3 … failed to suspend` between them), before any restart
    - [ ] If unplugging doesn't fix it: an automatic dwc3 rebind (unbind / bind `a600000.usb`, the recovery planned for task D), on a dev image first
    - [ ] Was it LTE (the bearer coming up, a TX burst near the cable) or the laptop's port? Try `data on` / `off` a few times with USB in on the first port and on another; watch the laptop's `journalctl -k`
    - [ ] While it fails the waiter still asks every ~45 s (each try about 16 s with programs frozen): a longer pause after repeated failures?
- [ ] **Mobile data session** (must-have before launch). Owner's direction (2026-12-01): ModemManager, **receive-only SMS**, **data on demand, off by default**, "option B": no polkitd, `phonectl` → root helper through one sudo rule (as `first-start.py`)
  - [x] Research (session 28, [docs/notes/mobile-data-research.md](docs/notes/mobile-data-research.md)): **B without polkitd doesn't work** (Debian's `modemmanager` Depends on `polkitd`; without it root is refused too). Kernel data path complete
  - [x] **Owner** (2026-12-01, left to the planning chat): polkitd granting nothing + B's helper; SMS readable by root + `phone` (agents included until their own user); roaming off by default; firewall first; SIM PIN off for the first test, `phonectl sim unlock` before launch
  - [x] ADRs: [0023](docs/adr/0023-mobile-data-sms.md) mobile data + SMS, [0024](docs/adr/0024-firewall.md) firewall (planning chat, 2026-12-01; 0004 and 0021 notes)
  - [x] Build the firewall first (ADR 0024): nftables, `phonectl firewall status`, sync with auto-revert, tests (session 29, VM-tested)
  - [x] Firewall on the phone (session 34, flash of `227fcf5`): loaded (`source: kernel`), on at boot; SSH over USB and Wi-Fi, USB DHCP (laptop got 10.66.0.9), Wi-Fi reconnect after restarts, LLMNR / mDNS off
  - [ ] Release images: SSH on USB only, or Wi-Fi SSH as an opt-in (ADR 0024 "revisit")
  - [x] Build, part 1 (session 30, VM-tested; ADR 0023 points 1–6, 9 data verbs, 10, 11): packages, polkit rule, D-Bus policy, enable-modem unit, `SuccessExitStatus=4`, `modem.py` + sudo rule, `phonectl modem status` / `data`, `lpl-mobile-data.service`, LLMNR / mDNS off, tests, manual, map
  - [x] Build, part 2 (session 31, VM-tested): "New SMS" watcher (`phonectl sms watch`) + `on-sms` hook, `phonectl sms list|read|delete`, `phonectl sim unlock` + "SIM locked", SMS storage on the SIM, quick-settings data tile; review fixes (route metric 2048, `polkit-agent-helper-1` without setuid)
  - [x] Planning chat's changes (session 32, VM-tested; ADR 0023 notes): `sim unlock` never takes the last attempt (nor an unreported count); the SMS watcher's first run marks stored messages as seen ("N stored SMS", no hooks)
  - [x] Flaky smoke check "modem: nftables stop" (seen once, session 32): `systemctl stop nftables` also kills the data service's `nft monitor`, and if `modem.py` notices that before its own SIGTERM, `ended` is "nft monitor stopped" (data is off and cleaned up either way; the tile would say "failed", not "stopped")
  - [x] **Again, with `ip monitor`** (session 42, 1 of 5 full runs and CI on `1d025cc`: `ended` "ip monitor stopped"): the stop's SIGTERM went to the service's whole control group, so `ip monitor` could die first too; session 33's fix covered only `nft`. **Fixed** (owner's OK, `3a395e0`): `KillMode=mixed` in `lpl-mobile-data.service` (SIGTERM to `modem.py` only; it kills and reaps its monitors itself); checks for it; ADR 0023 note. No other unit has the pattern. Not on the phone yet (next sync)
  - [x] Mobile data on the phone (session 34): came with the flash of `227fcf5`; `phone` refused (`pkcheck` as the active session, `mmcli`), helper not setuid, `systemctl --failed` empty without a SIM. Old hand-install order, for the record: Without a flash, in this order, as root there: `nftables` installed (firewall task above); `make sync TARGET=phone` (polkit rule and D-Bus policy in place **before** the packages); copy the device overlay's `qcom-modem-setup.service.d/lpl.conf` (the sync leaves device overlays out); `apt update && apt install --no-install-recommends modemmanager`; `dpkg-statoverride --update --add root root 0755 /usr/lib/polkit-1/polkit-agent-helper-1`; `systemctl enable lpl-modem-enable`; add `data` to `quick_tiles=` in the phone's `/etc/lpl/device.conf` (the sync never touches it); restart the phone (**no `udevadm trigger`**; the SMS watcher starts with the new session). Then: refused as in `tests/modem.sh` (`pkcheck`, `mmcli`), `systemctl --failed` empty without a SIM
  - [x] Phone + SIM (SIM PIN off; session 34, a prepaid LTE SIM, the carrier's APN; answers in the note): the note's open questions (clean boot finds the net port, SIM session, LTE data, `phonectl data on` with the real APN, IPv4 / IPv6, both `ip route` and `ip -6 route` prefer Wi-Fi when both are up, SMS on 4G, where SMS are stored with `rmtfs -r`, battery, suspend, Wi-Fi / CrashDump with the modem active)
    - [x] **MTU (found on the phone, fixed `5441f69`):** rmnet's `qmapmux0.0` takes at most 1496, the network says 1500 → the first `data on` failed; the helper keeps the link's MTU now. Synced to the phone (backup `/var/lib/lpl/sync-backup/20261201-234145`)
    - [x] Re-enable after a resume: **not needed** (one 86 s suspend: modem enabled, data still connected and working; ModemManager resyncs). Longer suspends: not tried
    - [x] **SMS are not stored** (seen session 34): ordinary (class-less) SMS are routed transfer-only by the modem and were gone after a restart. **Planning chat's decision** (instead of storing on the SIM): the watcher saves each complete message in `~/.local/share/lpl/sms/` and deletes the modem's copy; `sms list|read|delete` on that store (session 35, VM-tested; ADR 0023 notes)
    - [x] **SMS store on the phone** (session 35, synced over Wi-Fi): a normal and a long SMS (170 characters, two parts) saved once each, with "New SMS"; still there after a restart (ModemManager then had none). Found: the phone's SMS have no storage and can't be deleted in ModemManager, so the watcher skips that delete
    - [ ] Not tried with the store: an SMS that lands on the SIM (class 2 or a SIM that stores them): saved, then deleted there; an SMS arriving during suspend
    - [x] "New SMS" while locked and with the screen off: an SMS sent during suspend **doesn't wake the phone**; it arrives and shows at the next wake (Power key). Not tried: locked with the screen off but awake
    - [ ] Battery drain with the modem enabled; the `/dev/qrtr0` warning (a long SMS: done, session 35)
    - [ ] Last, with the PUK at hand: SIM PIN on, "SIM locked" at boot, `phonectl sim unlock` (attempts left shown? the phone's modem **does** report them: `sim-pin (3)`, `sim-puk (10)`; one wrong PIN: count goes to 2; then the right one)
  - [x] Dock mode: wired DHCP routes (networkd, metric 1024) rank below mobile data (1000) — mobile route metric 2048 (session 31)
  - Hand test (owner, 2026-11-30, purged the same day), corrected by the research: "Failed to find a net port" = installed on a running system (gone after `udevadm trigger` + restart; then `sim-missing`); `qcom-modem-setup` is in Debian's `qcom-phone-utils` and failed only for lack of a SIM; the Wi-Fi drop followed the `udevadm trigger --subsystem-match=net` (likely cause), not the ModemManager restart
- [x] machine-id is made at image build: the same on every phone flashed from one image (USB gadget MAC, DHCP ids derive from it). **Release images: fixed** (made on the first boot, ADR 0022). **Own builds too** (owner): `image/first-boot-id.sh` in every recipe (session 26)
- [ ] Suspend: does the SoC reach deep sleep? Measure the drain (`qcom_stats` stayed 0)
- [x] Time sync in all images: `systemd-timesyncd` (ADR 0016); seen on the phone (2026-11-28)
- [x] First-boot checklist: audio, suspend, lock, browser, nav bar (2026-11-28/29)
- [ ] QEMU boot of the OnePlus 6 kernel + initrd + rootfs as a test (arm64 `virt`, root on USB storage; done by hand in session 17)
- [x] Device recipe: trim to an explicit package list after recording what runs (no NetworkManager; keep the modem packages, ADR 0023; keep or replace `qcom-phone-utils`' initramfs + boot image hooks) — session 45: recorded read-only on the phone, explicit list with reasons ([note](docs/notes/oneplus6-package-list.md)), ADR 0013 note; images built and compared with a local 6.18.65-1 override (kernel, below)
  - [x] On the phone with the next flash (session 46, `7f03e71`): first boot's droid-juicer run clean, Wi-Fi, sound card, modem + data (IPv4 + IPv6), SMS, suspend / resume with data and one-press wake, ModemManager's quick-resume drop-in live, zram, no failed units (runbook "Real-phone log"). Bluetooth not used
  - [ ] Unsure, kept: `systemd-zram-generator` (zram held 4 KiB when recorded), `q6voiced` (call audio, running, comes with `qcom-phone-utils`)
- [x] **OnePlus 6 kernel: the pinned 6.18.61-1 is gone from Mobian (2026-12-05)** — owner: both. **Our copy of every pinned package** (`.deb` + source, a GitHub release per pin, checksums in `image/devices/oneplus-enchilada/pinned-packages.txt`; Mobian first, else our copy, else the build fails; ADR 0013 note, device README) and **the pin moved to 6.18.65-1** (session 46, `7f03e71`; green arm64 run 47546735741; flashed and checked on the phone). 6.18.61-1 couldn't be kept (no `.deb` or source left anywhere); `out/oneplus6-227fcf5/` stays the way back to it
  - [x] **6.18.65-1 soak** (overnight 2026-12-05/06, 12.5 h on battery, locked, data + Wi-Fi on): **passed** — one suspend all night, no self-wake (woken by the owner's Power press); 390 mAh, ~31 mA (6.18.61: ~28 mA over an hour); no storage errors, no failed units; LTE and Wi-Fi back after resume. Record: `out/phone-notes/soak-20261205/`
  - [ ] A new pin is still a few manual steps (device README "Pinned packages"); a script if it happens often
  - [x] With it, device audit: move hard-coded OnePlus 6 values into `device.conf` (session 26: `scale=` — was `lpl.scale=2.5` on the boot command line and session-files.sh's default — and `keyboard_height=`; everything else in the shared overlay, `phonectl`, `bars.py`, `quick.py` is found at run time or already in `device.conf`)
- [x] Debian `trixie-security` + `trixie-updates` sources in the images (VM and device), checked by the tests (session 13)
- [ ] On the phone: rotation and DPI (first-boot checklist #26; the rest is checked)
- [ ] Kernel config: USB OTG/role switch + `gud` module (dock-mode groundwork)
- [x] **"Which image is this?"** (owner, 2026-12-07): `IMAGE_ID`, `IMAGE_VERSION`, `BUILD_ID` in os-release (`build-image.sh` → `image/os-release.sh`), `image` in `phonectl status --json`, in the release notes, asked for by the phone manual's "Proposals". On the phone with the next flash
- [x] **CI flake: the netconsole smoke check** (failed twice in CI: runs 47847285311 and 47920918319, 2026-12-07; "kobject_add_internal failed for usb0 (error: -2 parent: net)", all three tries). **Cause (2026-12-08, reproduced in the VM):** after the ECM gadget's `usb0` goes, the kernel (6.12) keeps its empty `net` class directory under `gadget.0` (also without `g_ether`, and waiting doesn't free it); the tests unloaded `dummy_hcd` between runs, its reloaded `gadget.0` can get the old address, the kernel reuses the stale directory and gadget starts fail, mostly for the rest of the boot (usb test then netconsole test in a loop: failing from round 8 of 20 on). **Fixed in the tests:** `dummy_hcd` is loaded once and never unloaded during a run, the netconsole setup's retry loop is gone; a second, rarer race (the host-side interface looked up as `usb1` just before udev renames it) fixed by looking it up again after `udevadm settle`. Then 30 / 30 rounds clean (6 + 10 checks each, no kobject errors). Not a phone problem: its controller (dwc3) is never unloaded. The kernel's leftover directory: upstream list, low priority

## Next features (in this order)
1. [x] On-device agent context + user layer ([ADR 0020](docs/adr/0020-agent-context-user-layer.md),
   session 21): manual, `phonectl user export|import`, `make sync TARGET=phone`, on the
   phone without a reboot
   - [x] `sudo` asks root's password (allowlist: `phonectl timezone`), root SSH key in own
     builds, `phone` out of `input` / `video` (ADR 0020, session 21)
   - [x] Phone session restarted without the two groups; checks over SSH ok (21:57)
   - [x] Owner, on the phone: passwords changed, logged in, all works (2026-11-29)
   - [ ] Claude Code install + login on the phone, an agent working from the manual;
     verify the dedicated credential (`claude-code.md`)
   - [ ] **A separate user account for agents on the phone, with its own ADR — before
     agents run unattended** (ADR 0020 "Sudo and root"); it gets **no SMS access** (ADR 0023)
     and none of `phone`'s sudo rules (`modem.py` deletes SMS and tries SIM PINs); `su`
     only for `phone` (`pam_wheel` or similar), the agent user gets no `su`
     — **still a must before unattended agents** (planning chat, 2026-12-06): the app
     sandbox below ([proposal](docs/proposals/app-sandbox.md)) is for third-party apps and
     doesn't replace it
   - [ ] On the phone: the dev setup (local clone, `make sync-local`, fetch to the laptop). A read-only HTTPS clone of the public repo on the phone is fine (owner, 2026-12-07: no account, token or push; review on the laptop before running anything from a branch); `dev-setup.md` describes it
   - [x] Export before a flash, import after it (first real run, 2026-11-30)
  - [ ] `phonectl user import` doesn't apply the imported `font.conf` to the open terminal (it did after the restart)
   - [x] Flaky smoke check "locking fails at start: fail closed": test bug, fixed (`4bf9254`)
2. [x] Quick settings panel ([spec](docs/specs/quick-settings.md), ADR 0021; session 25,
   built before the agent steps above at the owner's request), synced to the phone
   - [x] Owner check on the phone by touch (2026-11-30): good; lag and the silent volume
     range fixed after it
   - [x] Suspend and power from the panel on the phone, kernel 6.18 (owner)
   - [x] Owner: 0 % and ♪ mute work on the OnePlus 6 (2026-11-30)
   - [ ] OnePlus 6: is 5 % the right brightness floor
   - [ ] `brightness set` while the screen is off: untried on the phone
   - [ ] Flaky smoke check "panel: volume" (`tests/smoke.sh`, volume slider / mute / sliding
     unmutes): failed once in a local `make test` (before 2026-12-07), passed on rerun; not
     seen in CI. Next time: keep `out/smoke-failure.log` and the screenshot
3. [ ] Push-to-talk voice, proposed, after 1 and 2: [docs/specs/push-to-talk.md](docs/specs/push-to-talk.md)
   - [ ] Step 1: benchmark whisper.cpp on the phone, CPU vs Vulkan (turnip), models tiny/base/small (spec)

## Project
- [x] License: GPL-3.0-or-later (code), CC BY-SA 4.0 (docs) — ADR 0011, LICENSE, LICENSE-docs, SPDX headers
- [ ] Check Mobian's contribution/AI policy (ADR 0006 follow-up)
- [x] Private GitHub repo during early development (the archive since the public release)
- [x] CI building the VM image + smoke test (GitHub Actions `ci.yml`; weekly `arm64.yml`, session 11)
- [x] Build robustness: apt retries 3x in all images; CI reruns an image build once on network errors (session 15)
- [x] Project name: light-phone-linux (ADR 0009)
- [x] Rename internal prefix `tpl` → `lpl` (paths /etc/tpl, /usr/share/tpl, ~/.config/tpl, app_ids, kernel args, image name, hostname, Makefile header); `make test` must pass
- [ ] Owner: review the sway crash draft (`docs/notes/sway-layer-shell-crash.md`); Debian backport of sway 0356a020c1?
- [ ] Podman (rootless) support for the debos container (ADR 0008 follow-up)

## After launch (parked by the owner, 2026-12-02)
- [ ] **User-layer backup to the user's own git repo** (owner, 2026-12-07; **spec by the planning chat first**, then a builder session): `phonectl user remote set URL` / `push` / `restore`, with a per-phone deploy key (made on the phone; the user adds its public half to their repo with write access to that repo only), an optional daily push (off by default), and an optional restore step at the first start (after the SSH key step). User guide `docs/guides/backup.md`. Today's way stays: `user export` / `import` (ADR 0020). Open for the spec: what goes in (the user layer only, as `export`; never SMS, Wi-Fi passphrases or keys), private repo only, the key's place and rights, and what `restore` does to local changes
- [ ] **App sandbox v1 together with the first messenger** ([proposal](docs/proposals/app-sandbox.md), proposed; planning chat, 2026-12-06): the `tui-net` profile, the manifest field `sandbox =`, a D-Bus proxy for notifications only, tmux `allow-passthrough off`; bubblewrap + `xdg-dbus-proxy` (new packages: ADR first). GUI profiles (Wayland security context), the seccomp list and per-app firewall rules later
- [ ] On-screen keyboard: Ctrl / Alt kept across layers, Ctrl with `` ` `` `[ ] \`, Alt with letters. Needs our own wvkbd layout (layouts are compiled in: own build = ADR). Owner doesn't miss them; Ctrl+C / Ctrl+D and Esc work
- [ ] **Parked (owner, 2026-12-04): remote debugging over WireGuard** (dev images only, after release): phone and laptop both connect to the owner's cloud WG hub; the phone pushes a snapshot to the laptop at each wake (over SSH, payload encrypted end to end); keepalive only while Sleep is off, for live SSH; the hub lets the phone reach only the laptop's snapshot port; a restricted laptop key. Needs an ADR (new package, firewall note)

## Known issues at launch (OnePlus 6; stay open, the public README will link here)
One line each; the details are in the items above.
- **Headphone jack, built-in mic:** while anything is plugged in, the bottom (default) microphone records silence; the top one works.
- **Headphone jack, headset mic:** a headset's own microphone records nothing (one headset tried).
- **Sound after waking:** once, the speaker played garbled after a suspend with a browser stream open; closing the tab fixed it. Not reproduced.
- **Dark screen at power-on:** once the screen stayed dark through a whole boot (no boot messages) though the phone was up; Power twice brings the PIN pad.
- **Keyboard stops typing / stuck pane:** three times letters from the on-screen keyboard stopped reaching the terminal; the last time only one tmux pane (Ctrl+C / Ctrl+D still got through) and a new window typed fine. Cause unknown.
- **Qualcomm CrashDump Mode:** 4 times in about 9 days (3 at a reboot, 1 while running); hold Power ~20 s to start again. Below Linux; cause unknown.
- **No sound card after some boots** (3 of 29 on 6.18): a service reconnects the audio DSP and the card comes back by itself.
- **Only the earpiece after a restart** (images before `oneplus6-release-83d5898-run48046357312`): a restored mixer state loses the speaker / headphones profile. Fixed from that pre-release on (ADR 0026 note, 2026-12-08); on an older image, as root: `systemctl mask alsa-restore.service`, `rm /var/lib/alsa/asound.state`, restart.
- **USB link to a laptop dropped once and left the phone unable to suspend** (2026-12-07): the screen goes dark but the phone stays awake; a restart fixes it (newer builds say "Phone can't sleep"). Another laptop port helped where the first one stopped seeing the phone.

## Before publishing (parked by the owner until then, 2026-11-29)
- [x] Before a phone leaves the desk: the user image still has password / PIN 1234 (`rootfs.yaml`); passwordless sudo is gone (ADR 0020). Release variant: no PIN until the first start (ADR 0022)
- [x] Before going public: check the "Light Phone" trademark/brand clash (ADR 0009) → renamed to **Linux Pocket Lab**, `lpl` kept, org `linuxpocketlab` ([ADR 0025](docs/adr/0025-project-name-linux-pocket-lab.md))
- [x] Rename session (Sonnet): the name in docs, README, manuals, map, image metadata; logo files from `out/logo/` into the repo (ADR 0025; session 44)
- [x] Owner: may the logo be reused under CC BY-SA 4.0? `LICENSE-docs` covers everything under `docs/`, `docs/assets/logo/` included — **owner (2026-12-06): no logo-use note**, it stays under `LICENSE-docs` (ADR 0025 notes)
- [x] With the fresh public repo: README badge URLs, and the `light-phone-linux` paths in `dev-setup.md` and the flashing runbook (session 44's list in STATUS) — `linuxpocketlab/linux-pocket-lab`, `~/src/linux-pocket-lab` (session 50)
- [x] EU trademark search for "Linux Pocket Lab" (EUIPO TMview) before launch — **done by the owner (2026-12-06):** nothing with "Linux Pocket Lab" or "Linux Pocket"; "Linux" itself: attribution line in the README, no sublicence for now (ADR 0025 notes)
- [x] Release prep (planning chat, 2026-12-06, from the app sandbox proposal): check `dev.tty.legacy_tiocsti=0` (no keystroke injection into a terminal through TIOCSTI) and a stricter `kernel.yama.ptrace_scope` (2: only root may attach) for the image. First find out whether anything of ours needs either (TIOCSTI: none known; ptrace: `gdb` / `strace` by the user, a debugger in an agent's toolbox) — **done (session 48):** nothing of ours needs either; `90-lpl-hardening.conf` in all images with `legacy_tiocsti = 0`, `ptrace_scope = 1` (1, not 2: `phone` keeps tracing its own children); both already the kernels' defaults; smoke checks + ADR 0022 note; on the phone with the release flash
- [x] Before publishing any built image: a release variant with **no SSH key**, root's included, the PIN chosen at first start (no `1234`), **no passwordless sudo**; the release build fails if any of these slip in. Own builds stay as they are — ADR 0022, `make image-oneplus6-release`, `make test-release` (session 26; built and checked, not flashed)
  - Owner decisions 2026-11-30 (ADR 0022), built in session 26 (VM-tested, not on a phone):
  - [x] `phonectl wifi connect` without root: iwd agent over D-Bus, no `.psk` through `sudo`
  - [x] First start: required admin (root) password after the PIN (at least 8 characters, not the PIN): `phonectl setup` in the main terminal, nothing else opens until it is set
  - [x] PIN: at least 6 digits
  - [x] `arm64.yml` weekly: build and check the release image instead of the locked one (not run yet)
  - [x] SSH key on a release phone: `phonectl ssh import gh:USER` + `phonectl ssh pair` (10 min, USB only, admin password); keys in root's `/etc/ssh/authorized_keys/`
  - [x] **Must, before the release flash (owner, 2026-12-06; release-prep session, not before): flash only images CI built.** Today CI uploads only `boot.img` + the package list (no rootfs), so the 6.18.65-1 flash (session 46) was a local build checked against CI. The manual `arm64.yml` run attaches the flashable OnePlus 6 images (`boot.img` + rootfs, compressed, e.g. zstd; split any file over GitHub's per-asset limit) plus `SHA256SUMS` to a draft / pre-release named after the commit and the run, instead of workflow artifacts (private-repo artifact quota). The runbook's flash steps download from that release with `gh` and check the checksums; flashing a local build then needs the owner's explicit OK each time. **Done (session 48):** `scripts/release-assets.sh`, the last step of manual runs; tested with run 47651774370 (`oneplus6-release-17e5eea-run47651774370`, 0.57 GB zst, upload 69 s); only the release image (CI's first-boot image has a throwaway key and `1234`)
  - [x] On a phone: the release image's first start, Wi-Fi connect without root, `ssh import` / `pair` over real USB (session 48, 2026-12-06, `17e5eea` from CI's assets; runbook log)
  - [x] **Clock at a release phone's first start** (found session 48): the clock starts at systemd's built-in floor (April 2026) until time sync (41 s after Wi-Fi here); HTTPS fails meanwhile (GitHub's certificate is from 2026-10-30), so the first `phonectl ssh import gh:` failed. Proposed: the image's build time as the floor (`touch /usr/lib/clock-epoch` last in the recipe; systemd sets the clock to at least its mtime at boot), and `ssh import` saying "the clock is not set yet" when `timedatectl` isn't synchronized. Owner: do it (2026-12-06). **Done (session 49):** `/usr/lib/clock-epoch` from the build in every image (`first-boot-id.sh`); `make test-release` boots with the RTC at 2020 and no internet and finds the first boot dated at the build; `check-oneplus6` checks the file. On the phone 2026-12-07 (`cabebfa`, runbook log): the clock started at the build time, both boots' journals too
  - [x] **Time zone at the first start** (owner, 2026-12-06; session 49): `phonectl setup` asks "Time zone [UTC]:" after the admin password (IANA name or a city; Enter keeps UTC), sets it with `phonectl timezone`. Smoke: a wrong name, then Enter; release test: a wrong name, then America/New_York. On the phone 2026-12-07: the prompt came; the owner pressed Enter (UTC) and set the zone later with `phonectl timezone`, without the admin password **The prompt stays as it is** (owner, 2026-12-07): city names (e.g. `berlin`) already work
- [x] History: owner decided (2026-11-30, `docs/notes/history-audit.md`): a **fresh public repo** from the current tree, no history rewrite here
- [x] Fresh public repo, after the trademark check: commits under the owner's GitHub no-reply address, **no `Claude-Session` links**, keep `Co-Authored-By`; under the GitHub organization `linuxpocketlab` (ADR 0025) — **done 2026-12-06 (session 50):** `linuxpocketlab/linux-pocket-lab`, first commit `cabebfa`
  - [x] Prepared (session 50): `publish/make-public-tree.sh` → one squashed commit in a separate local repo (no-reply author, sign-off, `Co-Authored-By`, no session links); privacy sweep (gitleaks + greps; report for the owner in `out/`, private)
  - [x] After the owner's "publish": create `linuxpocketlab/linux-pocket-lab` (description = VISION.md's tagline), push, settings (below); copy the two `pin-…` releases (owner's OK, 2026-12-06) (the public `arm64.yml` fetches them from its own repo; GPL source next to the image); the first public `arm64.yml` run → pre-release; AGENTS.md of both repos and the planning handoff — **done:** repo, push, settings, both `pin-…` releases copied (same files and sizes); `ci` green (308/308); arm64 run 47688506682 green → first public pre-release `oneplus6-release-cabebfa-run47688506682`
- [x] Before that: shorten `STATUS.md` to the current state (the session log stays in this private repo) — session 50: the public tree's STATUS.md is `publish/STATUS.md`
- [x] Before that, repo settings (agreed 2026-11-30): private vulnerability reporting on; fork PR workflows need approval for outside contributors; default token read-only; branch protection on `main` requiring `ci` and `dco`; a project contact address in `CODE_OF_CONDUCT.md` and `SECURITY.md` — address done (session 50: linuxpocketlab@antropotech.com); the settings with the publish — **set 2026-12-06:** private vulnerability reporting on; fork PR workflows of all outside contributors need approval; default token read-only, can't approve PRs; `main` protected: `ci` + `dco` required, no force pushes or deletions; topics; wiki off
  - Branch protection: **admins exempt for now** (owner, 2026-12-06: the only maintainer; the builder pushes to `main` as before)
  - [ ] **Remove the admin exemption once there are other maintainers** (then everything goes through PRs with `ci` + `dco`)
