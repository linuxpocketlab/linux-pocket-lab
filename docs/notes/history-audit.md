# Git history audit for personal data (before publishing)

- Date: 2026-11-30, by the builder (report only: nothing in the repo or its history was
  changed)
- Scope: every commit reachable from any ref (`git rev-list --all`: 182 commits on
  `main`, `test/kernel-6.12.117`, `test/kernel-6.18.61` and their `origin/` copies), every
  file version in them (each blob once) and every commit message and header. No tags,
  no stashes.
- Method: a scan script (regular expressions for e-mail addresses, `claude.ai` session
  links, IPv4, MAC addresses, `/home/…` and `~/…` paths, `user@host`, SSH public and
  private keys, tokens, Wi-Fi names, serial numbers / IMEI, time zones), plus a literal
  search for the owner's name, user names, the laptop's host name and time zone, the
  phone's serial number and the home Wi-Fi name (taken from the owner's local notes
  outside git; not written here). The script is not committed (it would have to carry
  those literals).

Personal values are shortened here on purpose: this file must be safe to publish.

## Findings

| # | What | Where | How many | Sensitivity |
|---|---|---|---|---|
| 1 | Owner's full name and personal e-mail address as author **and** committer | every commit header | 182 of 182 | **high** if the address should stay private |
| 2 | `Claude-Session: https://claude.ai/code/session_…` trailer (3 different sessions) | commit messages | 142 | medium: links to private sessions (others can't open them, but they identify the account's sessions) |
| 3 | `Co-Authored-By: Claude … <noreply@anthropic.com>` | commit messages | 181 | none (AI attribution, wanted by ADR 0006) |
| 4 | Owner's GitHub user name (repo URL) | `README.md` badges, `STATUS.md` ("Private GitHub repo: …"), `image/overlay/usr/share/lpl/agents/dev-setup.md` (`gh repo clone …`) | 3 files | low: public anyway once the repo is on that account |
| 5 | The phone's address on the home network (`192.168.0.x`) | `STATUS.md` (session 21) | 17 file versions | low: a private LAN address, but it hints at the home router |
| 6 | Local folder layout of the laptop: `~/lpl-backups/…`, `~/lpl-firstboot/…`, `~/src/light-phone-linux` | `STATUS.md`, `TASKS.md`, runbook, checklist | ~20 distinct paths | low (no user name; `/home/<user>` never appears, only `/home/phone` of the image) |
| 7 | Detailed timeline of the owner's use of the phone: clock times of flashes, restarts, when the phone was free, an overnight battery run with start/end times | `STATUS.md` (all sessions), runbook "Real-phone log" | throughout | low to medium: daily-routine detail nobody needs |

Searched for and **not found** anywhere in history: SSH public or private keys (the
injected key is passed at build time, never committed), tokens (`ghp_`, `github_pat_`,
`sk-ant-`, …), MAC addresses, the phone's serial number (only the placeholder
`oneplus6-<serial>`), IMEI, the home Wi-Fi name (a real one was removed from a spec
mock-up *before* its first commit, `bc659e2`), the laptop's host name, user name, `/home`
path of the laptop, time zone, any other e-mail address. No binary files. Addresses that
are not personal: `10.66.0.x` (USB network, ours), `127.0.0.1`, `192.168.27.50` (the
simulated Wi-Fi test), `127.0.1.1` (`/etc/hosts`).

Outside git, also public once a private GitHub repo is switched to public: **58 Actions
runs** with their logs (and any artifacts still kept: screenshots, `smoke-failure.log`).
No issues or pull requests exist.

## Options

**A. Rewrite this repo's history, then make it public.** `git filter-repo` with a
mailmap (author/committer → a GitHub no-reply address), a message callback that drops
`Claude-Session:` lines, and blob replacement for #5 (and #6/#7 if wanted).
- Keeps the 182-commit story of how agents built it (useful for ADR 0006's transparency).
- Every commit hash changes: **62+ hash references** in `STATUS.md`, `TASKS.md`, the
  runbook and the checklist point nowhere afterwards (filter-repo rewrites hashes in
  commit messages, not in file contents). The two `test/kernel-*` branches need the same
  rewrite or deletion; every clone (the laptop's, a phone's checkout) must be re-cloned.
- Old Actions runs stay attached to the repo and become public with it, unless deleted
  one by one (`gh run delete`).
- Old file versions still hold #7 unless rewritten too, which is a lot of hand work.

**B. Fresh public repository from the current tree.** One first commit (author: the
no-reply address, `Signed-off-by` per ADR 0006), after a content pass on the tree:
`STATUS.md` cut to the current state (the session log stays in the private repo), the
LAN address and personal timeline removed, badges/URLs pointed at the public repo.
- No old data at all: no history, no Actions logs, no session links.
- Loses the public history; hash references in the docs then point into the private
  repo (say so once, e.g. in `STATUS.md`: "commits before the public release are in the
  private development history").
- The private repo stays as the archive; development continues in the public one.

## Recommendation

**B, a fresh public repository.** The only data that really matters (#1, the personal
e-mail on every commit, and #2) would make A necessary anyway, and A breaks every hash
reference in the docs and still drags the old Actions logs and the detailed session
log along. The history's value (how it was built) can be kept in the private archive
and summarised in the public README.

If the owner prefers A: do it on a fresh clone, keep a backup bundle (`git bundle create
… --all`), decide on the `test/kernel-*` branches first, and delete the old Actions runs
before switching the repo to public.

## Owner decisions

1. A or B.
2. Author identity for public commits: GitHub no-reply address (recommended) or the
   current one.
3. `Claude-Session` trailers in future commits of the public repo: keep or drop (they
   are added by the builder's environment).
4. Whether the GitHub user name in the repo URL is fine (#4), or a project organisation.
