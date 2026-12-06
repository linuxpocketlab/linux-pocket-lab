# Push-to-talk voice — spec (trial)

- Status: **proposed** (owner, 2026-11-28) — implement after UI/UX round 1 and quick settings
- Related: ADR 0003 (phonectl), ADR 0012 (lock screen), on-device agent context (no ADR
  yet; TASKS), quick-settings spec, alert slider (below)

## Goal

Try voice on the real phone with the smallest useful setup: **hold to talk, release, the
phone acts on what you said**. Two modes only. The trial answers one question: *is voice
something the owner reaches for in daily use?* A wake word ("always listening") is
explicitly **out of scope**; it is decided after the trial (see "After the trial").

## Principles

1. **Local first.** Recording and speech-to-text run on the phone. Nothing leaves the
   phone unless the "to Claude" mode is used, and then only the transcribed text.
2. **phonectl first.** `phonectl voice …` verbs; buttons and keys only call them.
3. **Visible.** A microphone indicator in the top bar whenever the mic is recording.
4. **Never while locked.** No recording, no actions when the screen is locked.
5. **Lightweight.** Debian packages where possible; anything else needs an ADR.

## Modes

| Mode | What happens with the text | Default trigger |
|---|---|---|
| **Dictate** | typed into the focused window (terminal or browser) | short hold |
| **Ask** | sent to Claude (headless), answer shown as a notification, optionally spoken | hold + mode switch, or second key |

Mode can be changed with `phonectl voice mode dictate|ask` (and later a quick-settings tile).

## Triggers (try both, keep what feels best)

- **Nav bar 🎤 button:** press and hold = record, release = stop and process.
  Visual: button highlighted while recording (same accent as press feedback).
- **Hardware key:** hold **Volume down** ≥ 300 ms = record, release = process. A short
  press stays plain volume down. Works without looking at the screen.

## Alert slider (OnePlus 6, if the kernel exposes it)

Generic feature: `phonectl slider status [--json]`, hook `on-slider-change POSITION`,
mapping in `device.conf` (`slider_top=`, `slider_middle=`, `slider_bottom=`).

| Mapping | Top | Middle | Bottom |
|---|---|---|---|
| `classic` (default) | silent | vibrate | sound |
| `voice` (option) | **mic off** (hardware privacy switch) | push-to-talk | push-to-talk + spoken answers |

First step on the phone: check whether the slider shows up as an input device
(`libinput debug-events` / `evtest`). If not, this part waits.

## Step 1: benchmark whisper.cpp on the phone, CPU vs Vulkan (turnip)

Before the pipeline is built and the model or the packaging is chosen, measure on the
OnePlus 6 (SDM845: 4 fast + 4 slow cores, Adreno 630 GPU; Mesa's Vulkan driver for it is
**turnip**). Nothing goes into the image for this: a build in the user layer or a
scratch directory, removed afterwards.

- **Builds:** whisper.cpp for the CPU (NEON) and with the Vulkan backend
  (`GGML_VULKAN=1`). First check: `vulkaninfo --summary` shows turnip (Debian's
  `mesa-vulkan-drivers`), and whether Debian trixie packages whisper.cpp or its `ggml`
  (else a source build, which the image would need an ADR for).
- **Models:** `tiny`, `base`, `small`, each unquantised and quantised (e.g. `q5_0`,
  `q8_0`).
- **Input:** the same three WAV files (16 kHz mono, about 5, 15 and 30 s, one in the
  owner's usual language), each with a reference transcript; they also become the test
  files of `phonectl voice test`.
- **CPU settings:** `-t 4` and `-t 8` threads (the slow cores may make 8 slower).
- **Measure per combination:** time from start to text, cold (model loaded) and warm;
  peak memory; word error rate against the reference; 10 runs in a row for thermal
  throttling (does the 10th take longer?); battery drain over the batch; Vulkan's start-up
  cost (does it eat the gain on a 5 s clip?).
- **Where:** on the phone only (CI runners and the VM have no Adreno GPU). Not while the
  owner is using the phone.
- **Result:** a table in `docs/notes/` and a recommendation (backend, model,
  quantisation, threads) against the target below (< 3 s for a short sentence). The
  choice and the packaging go into the ADR this feature needs anyway.

## Pipeline

```
trigger down → record (PipeWire, 16 kHz mono, max 30 s)
trigger up   → speech-to-text (whisper.cpp, small model, local)
             → Dictate: type text into the focused window (wtype)
             → Ask:     claude -p "<text>" (continue session) → notification
                        (+ text-to-speech if enabled)
```

- **Audio:** this brings in PipeWire (needed anyway). Mute playback while recording.
- **Speech-to-text:** whisper.cpp with the `base` model (try `tiny` / `small` for the
  speed/quality trade-off; step 1's benchmark decides model and CPU vs Vulkan); language
  from `device.conf` (`voice_lang=`, default auto).
  Packaging: check whether Debian trixie has whisper.cpp; otherwise build it in the image
  recipe (ADR).
- **Claude (Ask mode):** Claude Code headless (`claude -p`, `--continue` for a running
  conversation), working directory = home, so the on-device manual (on-device agent
  context, no ADR yet) applies.
  Permissions limited to read-only tools + `phonectl`; anything else asks on screen.
  Only available when Claude Code is installed and logged in; otherwise Ask mode is
  hidden.
- **Text-to-speech (optional, off by default):** espeak-ng (in Debian) for the trial;
  Piper later if the robotic voice is the main complaint.

## phonectl verbs

| Verb | What |
|---|---|
| `phonectl voice start` / `stop` | begin / end a recording (used by button and key) |
| `phonectl voice mode dictate|ask` | switch mode |
| `phonectl voice status [--json]` | recording?, mode, model, last transcript, timings |
| `phonectl voice test FILE.wav` | run the pipeline on a file (for tests, no mic) |
| `phonectl slider status [--json]` | alert slider position, if present |

## Security and privacy

- Mic indicator in the top bar while recording; it can't be hidden.
- No recording and no actions while locked; locking stops a running recording.
- Ask mode never runs `sudo` or destructive commands without a tap to confirm.
- Recordings are deleted after transcription; transcripts kept only in memory
  (last one in `voice status` for debugging), not on disk by default.
- With the `voice` slider mapping, **top = mic off** must block recording completely.

## Tests

- VM/CI: `phonectl voice test` with a short WAV file in `tests/` → expected text
  (fuzzy match); Dictate mode types into a tmux pane; JSON verbs valid.
- Phone checklist: hold-to-talk by button and by Volume down; latency from release to
  text (target < 3 s for a short sentence with `base`); mic indicator; nothing works
  while locked; slider (if present).

## Measure during the trial (owner, 1–2 weeks)

- How often do I use it without thinking about it?
- Is release → text fast enough? Which model?
- Dictate vs Ask: which do I use?
- Do I wish I didn't have to press anything? (→ wake word)
- Battery impact (should be negligible: nothing runs between presses).

## After the trial

Decide in an ADR: keep as is, add local voice commands (fast path to `phonectl` without
Claude), or add a wake word **only while the screen is on / charging / docked**.
True always-on listening while suspended is not realistic on this hardware (no low-power
DSP path on mainline Linux).
