# Architecture map (3D)

An interactive 3D map of how Linux Pocket Lab is put together:

- the phone's software stack, one layer per slab
- `phonectl`, the single control point, as a column through the stack
- the laptop's build and test pipeline
- CI
- who does what (owner, planning chat, builder agent, agent on the phone)

**Open [`index.html`](index.html) in a browser.** It works straight from a checkout
(`file://`). three.js loads from a CDN, so the first load needs internet access.

## Using it

- **Drag** to rotate, **scroll** to zoom, **right-drag** to pan.
- **Click** a block, a person, a layer title or a platform for details:
  - what it is
  - its connections (click one to go there)
  - its files in the repo
  - the ADRs behind it
- **The gold column is `phonectl`.** Its rings mark the layers it acts on; click a ring to
  see that layer's verbs.
- **The light on each block shows its status:**
  - green: runs on the OnePlus 6
  - blue: built and tested in the VM / CI
  - amber: in progress
  - grey: planned (dashed and see-through)
- **Lines are flows:** build, deploy or flash, runtime, phonectl control, people and
  agents. Selecting something animates its own flows.
- **Left side:** the component list with search (`/`; Enter jumps to the first hit).
  Bottom left: pull the layers apart ("Explode"), hide planned items, flows or labels.
- **Keys:** `R` resets the view, `Esc` clears the selection.
- **Links:** `index.html#x-lock` opens a component, `#L3` a layer, `#ring-5` a phonectl
  ring, `#zone-laptop` a platform.

The header shows which commit the map describes.

## Files

| File | What |
|---|---|
| `index.html` | The page: scene and interaction. Holds no content of its own. |
| `architecture-data.js` | All the content: layers, components, statuses, flows, views. |
| `check.py` | Checks the content against the repo (Python stdlib). |
| [`HOW-TO-UPDATE.md`](HOW-TO-UPDATE.md) | When and how to update the map. |

License: the page and `check.py` are GPL-3.0-or-later, the content and these docs are
CC BY-SA 4.0 (ADR 0011).
