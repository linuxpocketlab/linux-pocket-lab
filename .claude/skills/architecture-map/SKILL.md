---
name: architecture-map
description: Regenerate the 3D architecture map in docs/architecture/ so it matches the repo. Use when a change adds, removes or renames a component, service, UI surface or phonectl verb, changes a component's status, adds an ADR or spec that the map shows, or when asked to update, refresh or check the architecture map.
---

# Regenerate the architecture map

The process is in `docs/architecture/HOW-TO-UPDATE.md` (agent-neutral; it is the source
of truth). Read it first, then follow these steps. They are the same steps with this
session's tools.

1. **Behind by how much?** Run `python3 docs/architecture/check.py`. It prints the
   snapshot commit, the number of commits since, and errors such as phonectl verbs
   missing from the map or ADR titles that differ.
2. **What changed?** Run `git log --oneline <snapshot>..HEAD` and
   `git diff --stat <snapshot>..HEAD` (paths: see HOW-TO-UPDATE.md). Read the STATUS.md
   sessions since the snapshot, new or changed ADRs and specs, and the changed files under
   `image/` that look architectural. Take statuses from STATUS.md: "on-phone" only where
   it says the thing was checked on the phone.
3. **Edit `docs/architecture/architecture-data.js`:**
   - nodes, edges, ring verbs, statuses
   - every old status that the changes made wrong: planned → built, in-progress → on the
     phone, removed parts
   - `snapshot` = the commit you described (`git rev-parse --short HEAD`), today's date
     and a short label

   Keep the JSON strict. Place new nodes on a free grid spot; widen a platform in `zones`
   only if one is full.
4. **Tidy and verify:**
   - `python3 docs/architecture/check.py --write` (ADR titles, canonical form)
   - `python3 docs/architecture/check.py --render out/architecture.png`
   - Read the PNG and look at it: overlapping blocks, labels off screen, a node far
     from its layer.

   Without a browser or network, say that the render step was skipped.
5. **Personal data:** the map is public. Read your diff for names, home paths, IPs,
   Wi-Fi names, serials or accounts. Use roles ("owner"), not names.
6. **Commit** only `docs/architecture/` paths, staged by name (never `git add -A`), in a
   commit of their own: `Architecture map: <what changed> (snapshot <commit>)`.
   Mention the map update in STATUS.md's session notes if you're closing a session.

Don't change `index.html` for content; only for how the map looks or behaves.
