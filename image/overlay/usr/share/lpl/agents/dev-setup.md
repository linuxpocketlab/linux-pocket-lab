# Developing the project on the phone (optional, not installed)

A local clone of the repository on the phone, to try changes on the real device. The
project is public: <https://github.com/linuxpocketlab/linux-pocket-lab>. **The repo
stays the source of truth; images are built on the laptop or in CI.** Steps that need
root are the user's (an agent has no root: rule 3 of the manual). Not yet tried on a real
phone.

## Rules

- Agents on the phone **commit locally only**: in the user layer (`~/.config/lpl/`), or
  in the clone on a branch `phone/short-topic`. Never on `main`.
- **No GitHub token, key or account on the phone**, and no push from the phone. Changes
  reach the project as a pull request that the owner or the builder agent on the laptop
  opens after review (below); the phone never opens issues or pull requests itself.
- Every commit: a DCO sign-off with the **user's** name and e-mail (`git commit -s`; the
  sign-off is the human's, the agent only prepares the commit), a
  `Co-Authored-By:` line for the agent, and no links to private chats or sessions.
- No secrets or personal data in commits: Wi-Fi names, addresses, the phone's serial
  number, SMS. The project is public; what you commit may end up there.

## Set up

From the laptop, as root (`git` is in the image, `make` isn't):

```sh
ssh root@10.66.0.1 'apt-get update && apt-get install -y --no-install-recommends make'
```
On the phone, as `phone`, either clone the public repo (read-only over HTTPS, no account
needed) and make sure nothing can be pushed from it:

```sh
git clone https://github.com/linuxpocketlab/linux-pocket-lab ~/src/linux-pocket-lab
git -C ~/src/linux-pocket-lab remote set-url --push origin no-push
```
or, without internet on the phone, start empty and let the laptop bring it (over USB the
phone is `10.66.0.1`; in the laptop's checkout):

```sh
git init -b main ~/src/linux-pocket-lab                                   # on the phone
git push phone@10.66.0.1:src/linux-pocket-lab origin/main:refs/remotes/origin/main  # on the laptop
```
Then, on the phone, the name in every commit and sign-off (public: ask the user which):

```sh
git -C ~/src/linux-pocket-lab config user.name "NAME"
git -C ~/src/linux-pocket-lab config user.email "EMAIL"
```
To bring `origin/main` up to date: `git fetch origin` (clone), or repeat the laptop's
push.

## Work (on the phone)

```sh
cd ~/src/linux-pocket-lab
git switch -c phone/short-topic origin/main
# edit, then try it on this phone:
DRY_RUN=1 make sync-local      # what would change
make sync-local                # apply the checkout's overlay (root's password, once)
make rollback-local            # one command back to what was there before
git add PATHS && git commit -s
```
- Read the repo's `AGENTS.md` and `CONTRIBUTING.md` in the clone first: they are the
  rules for changes to the project (tests, docs to update, ADRs).
- `make sync-local` asks for **root's password** and then runs **this checkout's script
  as root**: the user types it, after looking at what the branch changes. Typing it from
  the laptop (`ssh -t phone@PHONE`) is safer than on the phone while an agent runs.
- It copies `image/overlay/` onto the running system and keeps a backup
  under `/var/lib/lpl/sync-backup/`. It never touches `/etc/lpl/device.conf`, and does
  not apply device overlays (`image/devices/`), packages or recipes, or enable new units.
- The firewall rules (`/etc/nftables.conf`), if changed, are checked with `nft -c` and
  loaded at once; there is no connection to confirm them over, so look hard at them. From
  the laptop, `make sync TARGET=phone` undoes them unless a new SSH connection gets in.
- Changed sudoers files are checked with `visudo` and installed (0440), polkit rules
  too: these are root's rules, look at them as hard as at the firewall.
- It replaces files wholesale: look at the dry run first, and make sure the branch is not
  older than the phone's image.
- It changes the lock screen, SSH, sudo and network files if the branch changes them:
  only with the user's explicit request (rule 4 of the manual).
- A bad change can take away the screen or SSH. Have a second way in (SSH over USB, as
  root from the laptop) before applying anything that touches them.
- `make image` / `make test` don't run on the phone.
- A reflash removes the clone and the synced files: fetch it to the laptop first.

## Review and open a pull request (on the laptop)

```sh
git fetch phone@10.66.0.1:src/linux-pocket-lab '+refs/heads/phone/*:refs/remotes/phone/*'
git log --stat origin/main..phone/short-topic
git diff origin/main...phone/short-topic
```
**Read the whole diff before running anything from that branch**: the Makefile, scripts,
recipes and tests run on the laptop. Check the sign-offs and that nothing private is in
it (the maintainers' pre-push hook, `CONTRIBUTING.md`). Then push it to GitHub as a
branch and open a pull request; the description says it came from the phone's agent and
what was tried on the phone:

```sh
git switch -c from-phone/short-topic phone/short-topic   # rebase onto origin/main if behind
make image && make test
git push -u origin from-phone/short-topic && gh pr create
```
CI (`ci`, `dco`) runs on it; it is merged (squash) only on the owner's "merge" for that
pull request, like every other change.

Proposals in the user layer (`~/.config/lpl/proposals/`): read them from a clone **outside
the project**, `git clone phone@10.66.0.1:.config/lpl ~/lpl-phone-layer`. That clone is
personal data: never push it, or fetch it into the project repository. A proposal worth
doing becomes an issue (`gh issue create`, with the text checked for anything personal)
or a pull request as above; a security problem goes through `SECURITY.md` instead.
