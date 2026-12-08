# 0026 — Sound: PipeWire + WirePlumber as user services, routing by the card's UCM profile

- Status: proposed (planning chat's choice, owner's task 2026-12-05; text and details by the builder, 2026-12-06)
- Date: 2026-12-06

**Context:** sound was plain ALSA. The OnePlus 6 speaker played through `plughw:O6,2` by
hand, but the browser was silent: nothing applied the card's UCM profile (Mobian's
`alsa-ucm-conf`, ADR 0013) for ALSA's default device. Wanted: browser sound, the
microphones, speaker / headphones switching on the jack, one routing layer, and nothing
that keeps the phone awake.

**Checked first: Firefox and ALSA.** trixie's `firefox-esr` (153.8.0esr-1~deb13u1) **is**
built with `--enable-alsa` (about:buildconfig, read from its `omni.ja` in the VM,
2026-12-06), so Firefox alone does not need a sound server. That removes one reason, not
the others: with plain ALSA we would still need our own code to apply the UCM verb and
devices, a jack watcher to switch speaker / headphones, `dmix` / `dsnoop` on the UCM's
PCM names (per device) for more than one app at a time, and per-device mixer settings
for the volume; and Firefox's ALSA backend is one Mozilla doesn't support. PipeWire's
ALSA plugin (ACP) reads the UCM profile itself.

**Decision:**
- **Packages** (all images, `rootfs.yaml`, Debian trixie, no Recommends): `pipewire`,
  `pipewire-pulse`, `wireplumber`, `pipewire-alsa` (PipeWire 1.4.2, WirePlumber 0.5.8;
  24 packages with their libraries on the phone).
- **User services as Debian enables them:** `pipewire.socket` / `pipewire-pulse.socket`
  and the services for every user, **never root** (the units' own `ConditionUser=!root`).
  They start with the phone user's systemd instance. Firefox plays through the PulseAudio
  socket, ALSA programs through `pipewire-alsa` (ALSA's `default` is PipeWire).
- **Routing: the card's UCM profile, no routing code of ours.** On the OnePlus 6 it gives
  two outputs (Speaker, Headphones) and three microphones (bottom = default, top,
  headset). One WirePlumber rule (`/etc/wireplumber/wireplumber.conf.d/50-lpl.conf`, all
  images): **headphone outputs get a higher priority than the speaker**. The UCM profile
  ranks the speaker higher (200 against 30), and WirePlumber's default output is the
  available one with the highest priority; a route with the jack out is "not available"
  and skipped. So: speaker by default, the headphones while plugged in, the speaker again
  when unplugged. **The headset microphone is not preferred:** the OnePlus 6 profile
  takes it as available on the same jack switch as the headphones, also for headphones
  without a microphone; the built-in one stays the default, the headset's is chosen per
  recording. Bluetooth and camera monitors are off (no Bluetooth audio yet).
- **No realtime priority:** no RTKit (one more daemon) and `phone` not in the `pipewire`
  group (Debian's `limits.d` file would give every process of `phone`, agents included,
  realtime priority 95). Command-line clients don't ask for it
  (`/etc/pipewire/client.conf.d/50-lpl.conf`: `module.rt = false`; else each `wpctl`
  printed two RTKit warnings). Revisit if sound breaks up under load.
- **`phonectl volume`: the same verbs and output** (`get`, `set N`, `+N`, `-N`, `mute`,
  `unmute`, `--json`), now `wpctl` on the default output (`@DEFAULT_AUDIO_SINK@`):
  percent = PipeWire's volume × 100 (its cubic scale, as mixers show it), never above
  100 %; mute is PipeWire's; a new level ends a mute (as before). The quick settings
  slider and mute button call it unchanged. JSON: `available`, `percent`, `muted`,
  `mutable` (always true now), new `output` (e.g. "Built-in Audio Speaker") and `sink`
  (node name); **dropped** `controls`, `db`, `max_db` (ALSA mixer details). Without
  PipeWire, or with only its stand-in "Dummy Output" (no card), `available` is false with
  the reason. Each output keeps its own level (WirePlumber's state).
- **`device.conf`: `volume_controls`, `volume_max_db`, `volume_mute`, `volume_card`
  dropped.** PipeWire sets the level in software on top of a fixed hardware gain, has its
  own mute on every output and finds the card itself. The OnePlus 6 amp stays at what its
  driver sets, 16 dB (the old 100 %; no louder, nothing protects the speaker).
- **Volume keys** (sway, not `--locked`): `phonectl volume +5` / `-5`; while the PIN pad is
  up they do nothing.
- **Mic in use:** an orange dot in the status bar (`bars.py`) while any sound card's
  capture device is open, read from ALSA's status files (`/proc/asound/card*/pcm*c/sub*/
  status`) at each clock tick (2 s, only while the screen is on). Hardware-agnostic, no
  process started, and it also sees a recorder that goes around PipeWire. It stays up to
  about 5 s after a recording ends (PipeWire keeps the device open that long). Not on the
  lock screen (the PIN pad covers the bar).
- **Power:** WirePlumber suspends idle devices after 5 s (its default: the ALSA device
  is closed, nothing runs); PipeWire holds no inhibitor and doesn't block a suspend.
- **A card that comes late or not at all** (the 6.18 bug, `lpl-adsp-link`, ADR 0013):
  WirePlumber watches udev and takes the card when it appears; meanwhile the default is
  "Dummy Output" and `phonectl volume` says "no sound card".
- **VM:** an Intel HDA codec to a silent QEMU backend (`run-vm.sh`), so `make test` checks
  the services, the verb, playback, capture, idle suspend, a card gone and back, the
  dot, the volume keys and the browser against a real ALSA card.
- **Out of scope:** Bluetooth audio, the earpiece, notification sounds, call audio
  (`q6voiced` untouched).

**Consequences:**
- About 24 more packages on the phone; three user processes while logged in (RAM below).
- Firefox, `pw-play` / `pw-record`, `paplay`-style clients and plain ALSA programs all
  meet in one place; `wpctl status` shows what plays and records.
- What WirePlumber remembers (volumes per output, a default chosen by hand) is in
  `~/.local/state/wireplumber/`, not in the user layer.
- Root has no sound (its user instance never starts PipeWire): tests and agents play and
  record as `phone`.
- A UCM profile that names its devices differently from `Headphones` misses the
  headphones rule (a WirePlumber rule for that device then).
- **Measured on the OnePlus 6** (2026-12-06): see the notes below.

## Notes

**On the OnePlus 6 (2026-12-06, builder; PipeWire installed by hand, overlay synced, both
with the owner's OK):**
- Speaker through PipeWire: plays; soft volume, the amp untouched at 16 dB; the device
  is closed about 5 s after the last stream. Bottom and top mic record (nothing in the jack).
- **Jack:** a headset plugged in: the default output went to the headphones by itself
  (the rule above), the owner heard the test beep there; unplugged: back to the speaker,
  at its own level (30 %; the headphones kept theirs, 40 %).
- **Found: the headset's microphone records nothing** (the owner spoke; levels as
  silence) and the kernel's `Headset Mic Jack` stays off with that headset. Cause open
  (the headset's wiring standard, or the codec's jack detection). TASKS.
- **Found: while anything is in the jack the bottom mic (the default) records pure
  zeros**; the top mic works; after unplugging the bottom mic works again. Cause open (the
  codec's jack handling). Until then: with headphones in, record from the top mic. TASKS.
- **RAM:** pipewire 8 MB, wireplumber 11 MB, pipewire-pulse 2 MB proportional (PSS; 40
  MB resident together). **Idle:** none of the three woke up in 60 s (context switches
  unchanged), all 14 PCMs closed.
- **Browser:** the sound test page in the overlay: the three beeps and the video's tone
  heard, the bar moved (owner); Firefox's streams through PipeWire to the speaker.
- **After a resume** (60 s asleep, woken by Power): beep and bottom mic fine by the
  numbers, **but the owner heard the speaker garbled and noisy**, also from the browser,
  while the test page still held a stream open (it didn't release it; fixed since); a
  fresh stream after closing the tab was clean. **Not reproduced:** three more suspends
  (RTC wake, 5 s and 61 s; one with a plain open stream, two with the browser's) were all
  clean, with or without reopening the device (`pw-cli send-command ID Suspend '{}'`).
  Seen once, cause open, no workaround added. TASKS.
- **Locked idle drain with PipeWire** (Wi-Fi and mobile data on, as the session 46 soak):
  one suspend for the whole hour (12:01:24 → 13:07:03), woken only by Power (IRQ 185);
  **2871 → 2843 mAh in 66 min = ~25 mA** (soak without PipeWire: ~31 mA): no cost seen.
  A first hour before it (10:49 → 11:59) also slept through, but its start reading was
  unusable (the gauge still said "Full", 3190 of 2987 mAh); its percent (99 → 98) agreed.
  No PipeWire log lines, no failed units, the card there after both.

**HiFi lost after a restart: no saved mixer state on the OnePlus 6 (2026-12-08, builder;
the owner's report and the on-phone agent's, 2026-12-07):**
- **Seen:** after a restart PipeWire offered only the card's `Voice Call` profile (the
  earpiece): no speaker, no headphones, also after more restarts and with a fresh
  WirePlumber state. UCM itself still listed HiFi, and `aplay` on its PCMs worked.
- **Cause:** Debian's `alsa-restore` stores the mixer state at shutdown
  (`/var/lib/alsa/asound.state`) and restores it when the card appears. The WCD934x
  driver's capture links (`AIFn_CAP Mixer SLIM TXn`) read back per channel, not per link
  (`slim_tx_mixer_get` returns `tx_port_value[port]`): once HiFi has put TX7 on AIF1, TX6
  on AIF2 and TX0 on AIF3, all nine switches read "on" and are stored so. After a boot
  (all off) the restore's first write per channel wins, so all three land on AIF1; HiFi's
  own `cset`s are then no-ops (the value is already 1). The top and headset mics' DSP
  ports (`SLIMBUS_1_TX` 0x4003, `SLIMBUS_2_TX` 0x4005) fail to start (`AFE enable ...
  failed -22`), ACP's probe can't open the Headset mapping and drops the whole profile
  (`Profile HiFi not supported`). It had come with the first restart after the flash
  (the state saved then), hours before anything was run by hand; the agent's `alsaucm
  set _verb HiFi` didn't cause it.
- **Proven on the phone** (owner's OK): the nine links switched off and PipeWire
  restarted: HiFi back, speaker the default; the saved state restored onto cleared links:
  only Voice Call again, the same DSP errors; cleared again: HiFi.
- **Decision:** the OnePlus 6 keeps **no saved mixer state**. Its device overlay replaces
  Debian's `90-alsa-restore.rules` and adds an `alsa-restore.service` drop-in: both run
  `alsactl init` (the driver's defaults and the UCM boot sequence, exactly what `restore`
  does without a state file, as on a freshly flashed phone) and nothing is stored at
  shutdown. A state file left from before is never read. Nothing is lost: levels are
  PipeWire's (WirePlumber's state), routing is UCM's.
- **Visible:** `phonectl volume --json` has `voice_call_only` (true when the output is a
  `Voice Call` route because the card offers no other profile; the text form says so on
  stderr); the phone manual says to tell the user and to leave mixers and `alsaucm` alone.
- **Older images** (before this change): as root, `systemctl mask alsa-restore.service`
  and `rm /var/lib/alsa/asound.state`, then a restart (udev's restore then finds no file
  and runs init).
- The driver quirk itself (shared get, first-come put) is upstream's; reported later
  (TASKS).
