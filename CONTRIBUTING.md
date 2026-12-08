# Contributing to Linux Pocket Lab

Thanks for helping. This project is built mostly by AI agents with a human owner who
reviews and merges. People and agents follow the same rules.

## Before you write code

1. Read [AGENTS.md](AGENTS.md) (how the repo works, commands, conventions) and
   [STATUS.md](STATUS.md) (what's going on now).
2. Check [docs/adr/](docs/adr/): if your change goes against a decision there, open an
   issue first and propose a new ADR instead of just changing it.
3. Bigger changes (a new verb, a new package, a daemon, a device): open an issue first.
   New dependencies, daemons or frameworks need an ADR (AGENTS.md, "Conventions").

## Making a change

- Work on a branch; one topic per pull request, small commits with clear messages.
- Develop in the VM: `make image`, `make vm`, edit `image/overlay/`, `make sync`.
- `make test` must pass. Add a smoke check when you add a `phonectl` verb or a session
  component. After UI changes, look at `out/screenshots/`.
- Update the docs that the change touches: `STATUS.md`, `TASKS.md`, an ADR if you made
  or changed a decision, the agents' manual on the phone
  (`image/overlay/usr/share/lpl/agents/`), and the architecture map
  (`docs/architecture/HOW-TO-UPDATE.md`) if a component or verb changed.
- New files get an SPDX header (`# SPDX-License-Identifier: GPL-3.0-or-later`); Markdown
  falls under CC BY-SA 4.0 ([ADR 0011](docs/adr/0011-license.md)). Only copy code with a
  GPL-3.0-compatible license, and keep its notice.
- Never commit secrets or personal data: keys, tokens, passwords, Wi-Fi names, IP
  addresses of your network, serial numbers, your home directory path. SSH keys are
  injected at build time.

## AI-assisted contributions ([ADR 0006](docs/adr/0006-ai-contributions.md))

Welcome. The rules:

- **A human is responsible.** You read and understand every line you submit, and you
  sign it off (below). "The agent wrote it" is not a review.
- **Say so in the pull request:** which tool or model, and for what part.
- Keep the agent's context in the repo, not in a chat: decisions go into an ADR or
  `STATUS.md`.

## Sign-off (DCO)

Every commit needs a `Signed-off-by:` line with your real name (or a name you are known
by) and an e-mail address you can be reached at:

```sh
git commit -s -m "phonectl: …"
```

By signing off you agree to the Developer Certificate of Origin 1.1
(<https://developercertificate.org/>): you wrote the change, or have the right to submit
it under the project's licenses. An agent may prepare the commit; the sign-off is the
human's. Forgot it? `git commit --amend -s` (last commit) or
`git rebase --signoff main` (all commits on your branch), then push again.

## Pull requests and CI

- CI builds the VM image and runs `make test` on every pull request
  (`.github/workflows/ci.yml`, check `ci`); a docs-only one (only `*.md` and `docs/`,
  nothing under `image/`) gets only the architecture map's check, in seconds; `dco.yml` checks the sign-offs (check `dco`).
  Both are required to merge into `main`, and both run without secrets and with a
  read-only token; a maintainer approves the workflow runs of outside contributors.
- The slow arm64 and OnePlus 6 builds (`arm64.yml`) run weekly on `main` and by hand by
  maintainers; they don't run on pull requests.
- A maintainer reviews every change. Hardware claims ("works on the phone") need someone
  who tried it on the phone; say what you tested and how.

## Maintainers

- **Merging:** squash merge, only on the owner's explicit "merge" for that pull request,
  after `ci` and `dco` are green (AGENTS.md, "Roles & workflow"). Always with your GitHub
  no-reply address set as the merge commit's author:
  `gh pr merge N --squash --author-email "$(git config lpl.email)"`. GitHub makes the
  merge commit itself and otherwise may use another address from your account.
- **Private values stay out of pushes:** a local pre-push hook,
  [`scripts/pre-push-deny.py`](scripts/pre-push-deny.py), refuses a push whose commits
  carry an author or committer address other than your GitHub no-reply address, or add
  a value from your own private list: home Wi-Fi names, LAN addresses, carrier and APN,
  your phone's serial number, private e-mail addresses, whatever you don't want public.
  The list is yours and never goes into the repo. Install once per clone:

  ```sh
  install -d out && touch out/publish-deny.txt && chmod 600 out/publish-deny.txt
  # one fixed string per line (case ignored; blank lines and "#" lines skipped)
  ln -s ../../scripts/pre-push-deny.py .git/hooks/pre-push
  git config lpl.email <ID+login>@users.noreply.github.com   # the only address allowed
  scripts/pre-push-deny.py --range origin/main..HEAD     # check by hand: no output = clean
  ```
  `out/` is git-ignored (`make clean` deletes it: keep a copy of the list elsewhere).
  `tests/pre-push-deny.sh` (part of `make test`) checks the hook against a throwaway repo.
  The hook checks each new commit's author and committer address (only `lpl.email`; not
  set: the push stops) and its added lines, new file names and message against the list;
  not `Signed-off-by:` lines, nor `Co-authored-by:` lines with `lpl.email` or Claude's
  address, which carry your name on purpose. A hit names the commit, the file and the
  list's line number, not the value. No list: a warning, and the address check still runs. `git push --no-verify` skips it, for a false alarm
  only.

## Testing on a real phone

Read the runbook ([docs/flashing-oneplus6.md](docs/flashing-oneplus6.md)) completely
first, back up the phone's unique partitions, and know the way back to Android. Test
images carry your own SSH key and the PIN `1234`: don't hand such a phone to anyone.

## Conduct and security

- Be kind and patient: [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
- Security problems: **not** in a public issue; see [SECURITY.md](SECURITY.md).
