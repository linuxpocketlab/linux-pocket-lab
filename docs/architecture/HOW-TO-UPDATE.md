# Updating the architecture map

The map (`index.html`) draws whatever `architecture-data.js` says. Nothing is generated
from the code automatically. Updating the map means reading what changed and editing the
data file. `check.py` then compares the data with the repo and catches most drift. This
guide is for anyone: a person or any agent.

## When

Update the map in the same branch as a change that alters the architecture:

- a component is added, removed, renamed or moved: a service, a script, a UI surface, a
  recipe, a test suite, a workflow
- a `phonectl` verb is added or removed (`check.py` fails until the map shows it)
- a component changes status: built, on the phone, planned, dropped
- a new or changed ADR or spec decides something that's on the map
- a role or the workflow between people and agents changes

Not for bug fixes, test tweaks or wording changes. To see whether the map is behind,
run `python3 docs/architecture/check.py`: it prints how many commits came after the map's
snapshot.

## Steps

1. **Find what changed since the snapshot.** The commit is in `snapshot.commit` at the
   top of `architecture-data.js` and in the map's header.

   ```sh
   git log --oneline <commit>..HEAD
   git diff --stat <commit>..HEAD -- image/ scripts/ tests/ .github/ docs/adr/ docs/specs/ Makefile
   ```

   Read STATUS.md (sessions since then), new or changed ADRs and specs, and the changed
   files under `image/`. For statuses, STATUS.md is the evidence: "on the phone" means
   STATUS.md says it was checked on the phone.

2. **Run the check.** Its errors are a first to-do list (new verbs, ADRs, missing files):

   ```sh
   python3 docs/architecture/check.py
   ```

3. **Edit `architecture-data.js`** (the fields are described below):
   - add, change or remove nodes
   - add or change edges
   - put new phonectl verbs on a ring
   - change statuses
   - set `snapshot` to the commit you described (`git rev-parse --short HEAD` before your
     own commit), with today's date and a short label (for example the session)

4. **Tidy and check.** `--write` copies the ADR titles from `docs/adr/` and rewrites the
   file in its canonical form, which keeps diffs small:

   ```sh
   python3 docs/architecture/check.py --write
   python3 docs/architecture/check.py --render out/architecture.png   # needs Chrome/Chromium + internet
   ```

   `--render` loads the page in a headless browser and checks that it built every object;
   the screenshot is for a look. Without a browser, open `index.html` by hand and click
   two or three changed blocks.

5. **Commit** the data file (and the page, if you changed it) on its own, for example
   `Architecture map: quick settings, volume and Bluetooth verbs (snapshot abc1234)`.

## The data file

After `window.LPL =` the file is **strict JSON**: double quotes, no comments, no trailing
commas. Text may use `` `code` `` for commands and paths.

| Key | What |
|---|---|
| `snapshot` | `{date, commit, label}`: the state of the repo the map describes |
| `STATUS_INFO`, `GROUPS`, `FLOWS` | Statuses, colour groups and edge kinds, with labels and colours |
| `ADRS` | ADR number → title. **Don't edit**: `check.py --write` copies them from `docs/adr/` |
| `zones` | Platforms. `stack` holds one slab per layer (`layers[0]` is the bottom); the others (`laptop`, `ci`, `team`) are one platform each, with `origin`, `size`, `group`, `summary` |
| `phonectl` | The column: the layers it spans (`from`, `to`) and `rings`, layer → `{title, verbs}`. Each verb entry starts with the verb, e.g. `"volume [PERCENT\|up\|down\|mute]"` |
| `nodes` | The components (below) |
| `edges` | `[from, to, label, kind]`; `kind` is a key of `FLOWS`; `from` / `to` are node ids or `phonectl` |
| `views` | Camera presets `{label, pos, target}`; `overview` is the start view |

A node:

```json
{"id": "x-lock", "zone": "stack", "layer": 3, "at": [10, -3.8], "group": "security",
 "status": "on-phone", "title": "Lock screen (lock.py)",
 "summary": "One or two sentences: what it is and why it matters.",
 "details": ["Optional bullets: how it works, limits, open problems."],
 "files": ["image/overlay/usr/share/lpl/lock.py"], "adrs": ["0012", "0014"]}
```

- `id`: a short prefix by area plus a name: `hw-` hardware, `k-` kernel and boot, `s-`
  system, `x-` session and security, `c-` compositor, `u-` UI, `l-` user layer, `b-`
  laptop, `ci-`, `p-` people. Ids end up in links (`index.html#x-lock`), so keep them
  stable.
- `layer` only for `zone: "stack"` (0 = hardware … 6 = user layer).
- `at: [x, z]` is the place on the platform. On the stack the grid is
  x ∈ {-10, -5, 0, 5, 10} and z ∈ {-3.8, 0, 3.8}; `[0, 0]` is phonectl's column. A free
  place is needed (`check.py` refuses two nodes in one place).
- Optional: `w`, `h`, `d` (size), `kind: "person"` (a figure instead of a block),
  `ghost: true` (dashed: only for `status: "planned"`).
- `status`: `on-phone` (checked on the phone), `done` (built and tested in the VM or
  CI), `in-progress`, `planned` (spec or ADR, not built).
- `files`: repo paths that exist (`check.py` checks them). Not git-ignored paths like
  `out/`.

## Rules

- **The map is public:** no personal data. That means no names (use roles: owner,
  builder agent), home-directory paths, IP addresses other than the USB link
  `10.66.0.1`, Wi-Fi names, serial numbers, account names, tokens or private hostnames.
  `check.py` looks for some of these; it's a filter, not a guarantee.
- **Components, not files:** a node is something a reader would name when explaining
  the system. Small helpers belong in a node's `details` or `files`.
- **Say only what's established:** statuses and claims come from STATUS.md, the ADRs and
  the code. If something is unclear, leave the older status and say so in the commit
  message.
- **Change `index.html` only to change how the map looks or behaves.** Content goes in
  the data file.
