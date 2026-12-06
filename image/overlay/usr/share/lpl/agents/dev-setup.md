# Developing the project on the phone (optional, not installed)

A local clone of the repository on the phone, to try changes on the real device. **The
repo stays the source of truth; images are built on the laptop or in CI.** Steps that
need root are the user's (an agent has no root: rule 3 of the manual). Not yet tried on
a real phone.

## Rules

- Agents on the phone **commit locally only**: in the user layer (`~/.config/lpl/`), or
  in the clone on a branch `phone/short-topic`. Never on `main`.
- **No GitHub token, key or account on the phone**, and no push from the phone. The
  laptop fetches over SSH and merges after review.
- Say in the commit message that AI helped, and what was tried on the phone.
- No secrets or personal data in commits.

## Set up

From the laptop, as root (`git` is in the image, `make` isn't):

```sh
ssh root@10.66.0.1 'apt-get update && apt-get install -y --no-install-recommends make'
```
On the phone, as `phone`:

```sh
git init -b main ~/src/linux-pocket-lab
git -C ~/src/linux-pocket-lab config user.name "NAME"       # ends up in every commit
git -C ~/src/linux-pocket-lab config user.email "EMAIL"
```
On the laptop, in its checkout (over USB the phone is `10.66.0.1`):

```sh
git push phone@10.66.0.1:src/linux-pocket-lab origin/main:refs/remotes/laptop/main
```
Repeat that command to bring the phone's `laptop/main` up to date.

## Work (on the phone)

```sh
cd ~/src/linux-pocket-lab
git switch -c phone/short-topic laptop/main
# edit, then try it on this phone:
DRY_RUN=1 make sync-local      # what would change
make sync-local                # apply the checkout's overlay (root's password, once)
make rollback-local            # one command back to what was there before
git add PATHS && git commit
```
- `make sync-local` asks for **root's password** and then runs **this checkout's script
  as root**: the user types it, after looking at what the branch changes. Typing it from
  the laptop (`ssh -t phone@PHONE`) is safer than on the phone while an agent runs.
- It copies `image/overlay/` onto the running system and keeps a backup
  under `/var/lib/lpl/sync-backup/`. It never touches `/etc/lpl/device.conf`, and does
  not apply device overlays (`image/devices/`), packages or recipes, or enable new units.
- The firewall rules (`/etc/nftables.conf`), if changed, are checked with `nft -c` and
  loaded at once; there is no connection to confirm them over, so look hard at them. From
  the laptop, `make sync TARGET=phone` undoes them unless a new SSH connection gets in.
- It replaces files wholesale: look at the dry run first, and make sure the branch is not
  older than the phone's image.
- It changes the lock screen, SSH and network files if the branch changes them: only with
  the user's explicit request (rule 4 of the manual).
- A bad change can take away the screen or SSH. Have a second way in (SSH over USB, as
  root from the laptop) before applying anything that touches them.
- `make image` / `make test` don't run on the phone.
- A reflash removes the clone and the synced files: fetch it to the laptop first.

## Review and merge (on the laptop)

```sh
git fetch phone@10.66.0.1:src/linux-pocket-lab '+refs/heads/phone/*:refs/remotes/phone/*'
git log --stat origin/main..phone/short-topic
git diff origin/main...phone/short-topic
```
**Read the whole diff before running anything from that branch**: the Makefile, scripts,
recipes and tests run on the laptop. Then:

```sh
git switch main && git merge --no-ff phone/short-topic
make image && make test && git push
```

Proposals in the user layer (`~/.config/lpl/proposals/`): read them from a clone **outside
the project**, `git clone phone@10.66.0.1:.config/lpl ~/lpl-phone-layer`. That clone is
personal data: never push it, or fetch it into the project repository.
