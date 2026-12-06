# 0010 — Browser: Firefox ESR (vs qutebrowser)

- Status: accepted (2026-11-23)
- Date: 2026-11-23

**Context:** The browser overlay (ADR 0003: sway scratchpad, `app_id=lpl-browser`) needs a
browser. Candidates in Debian trixie: Firefox ESR and qutebrowser (QtWebEngine). Must also
be usable later on a 2–3 GB MSM8953 phone.

Measured in the dev VM (session 4): amd64, 2 GB RAM, 1080×2280 at scale 2.5, no GPU
(sway uses pixman; browsers render in software). PSS summed over all browser processes:

| | about:blank | + en.wikipedia.org/wiki/Linux |
|---|---|---|
| Firefox ESR 153, defaults | 630 MB | 881 MB |
| Firefox ESR, 1 content process, Fission off | — | 800 MB |
| qutebrowser 3.4, defaults | 571 MB | 695 MB |
| qutebrowser, `low_end_device_mode` + `process-per-site` | 486 MB | 601 MB |

The browser main process dominates (~500 MB for both): software rendering of a full-size
phone-resolution surface. On a phone with a GPU the absolute numbers will differ.

| | Firefox ESR | qutebrowser |
|---|---|---|
| RAM (above) | ~100–200 MB more | lower |
| Touch, small screen | toolbar, URL bar, tabs, back/reload are tappable; native touch scroll/zoom on Wayland | keyboard-driven, no tappable chrome; every action needs `:commands` (OSK) or our own buttons |
| Agent scriptability | `firefox-esr --new-tab URL` (remote to the running instance, verified); deep control via built-in Marionette/WebDriver BiDi, but `geckodriver` is not packaged in trixie | excellent: `qutebrowser ':cmd'` IPC to the running instance, userscripts, `:jseval` — no extra tools |
| Debian trixie packaging | `firefox-esr` 153.5.1esr, full security support (DSA updates); +464 MB disk, 39 packages | `qutebrowser` 3.4.0 + `qt6-webengine` 6.8.2; +526 MB, 101 packages, needs `qt6-wayland` (only a Recommends). Debian lists QtWebEngine as "limited security support, only for use on trusted content" (debian-security-support, deb10–deb13) |
| Wayland | native (default on Wayland); `--name` sets the app_id (verified) | native with `qt6-wayland`; `--desktop-file-name` sets the app_id (verified) |

**Decision:** Firefox ESR. A phone browser opens untrusted web content, so Debian security
support outweighs the ~100–200 MB RAM difference; it is also usable by touch without
extra UI. Agents get `phonectl browser open URL`; deeper automation (Marionette/BiDi) can
come later without changing the browser. System prefs in `/etc/firefox-esr/lpl.js` lower
RAM (1 content process, Fission off) and skip first-run pages.
phonectl runs Firefox on its own profile (`~/.local/share/lpl/browser`) with a
`userChrome.css` that drops Firefox's ~500 px minimum window width, so it fits a 432 px
(logical) phone screen at the real output scale instead of being cut off.

**Consequences:**
- RAM is the risk on a 2 GB device; re-measure on real hardware (GPU) before Phase 2 and
  revisit (qutebrowser, or a WebKitGTK browser) if Firefox doesn't fit.
- Site isolation is a per-device setting: on for devices with ≥ 4 GB RAM (e.g. OnePlus 6),
  off only on 2–3 GB phones (see TASKS.md).
- Small and reversible: the browser is one package, one prefs file and the
  `phonectl browser` verbs.
