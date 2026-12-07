# Claude Code on the phone (optional, not installed)

**Only where `sudo` asks for a password** (ADR 0020): if `sudo -n true` succeeds as
`phone`, it is an older system where anything running as `phone` is root; don't install.

Claude Code is software from outside Debian (rule 5 of the manual): **the user decides**;
an agent installs or updates it only after asking, says which way and which version, and
records it in `~/.config/lpl/installed.md`. Official instructions:
<https://code.claude.com/docs/en/setup>. It needs a Claude subscription or Console
account, internet, a correct clock, an ARM64 CPU and 4 GB of RAM or more (read there
2026-12-07).

Two ways, both from Anthropic. The apt way is the one exception to rule 5's "home only":
a signed repository the user adds as root, updated by apt like a Debian package.

| | apt repository | native installer |
|---|---|---|
| where | system-wide, `/usr` | the home: `~/.local/share/claude/`, link `~/.local/bin/claude` |
| who installs | the user, as root | `phone`, after `curl` is installed as root |
| checked by | apt, against Anthropic's signing key | by hand: a signed manifest of checksums (below) |
| updates | only when asked (`apt-get install --only-upgrade`) | itself, unless turned off (below) |
| on the phone | tried in QEMU only (2026-11-29, 2.1.326) | the owner's way on the OnePlus 6 since 2026-12-01 (runbook), after each reflash |

## Install: Anthropic's apt repository

In a root shell, from the laptop (`ssh root@PHONE`):

```sh
apt-get update && apt-get install --no-install-recommends curl gpg
install -d -m 0755 /etc/apt/keyrings
curl -fsSL https://downloads.claude.ai/keys/claude-code.asc -o /etc/apt/keyrings/claude-code.asc
gpg --show-keys --with-fingerprint /etc/apt/keyrings/claude-code.asc
```
Go on only if the one fingerprint shown is
`31DD DE24 DDFA B679 F42D  7BD2 BAA9 29FF 1A7E CACE`.

```sh
echo "deb [signed-by=/etc/apt/keyrings/claude-code.asc] https://downloads.claude.ai/claude-code/apt/stable stable main" \
  > /etc/apt/sources.list.d/claude-code.list
apt-get update && apt-get install --no-install-recommends claude-code
claude --version
```
Update only this package (never `apt upgrade` on the phone), as root:
`apt-get update && apt-get install --only-upgrade claude-code`.

## Install: the native installer (in the home)

`curl` isn't in the image: as root, once, `apt-get install --no-install-recommends curl`
(and `gpg` for the check below). Then as `phone`, **not** piped into a shell (rule 5):

```sh
curl -fsSL https://claude.ai/install.sh -o /tmp/claude-install.sh
less /tmp/claude-install.sh                  # read it first
bash /tmp/claude-install.sh VERSION          # a version number pins it; or "stable"
rm /tmp/claude-install.sh && claude --version
```
**Check the binary** (releases from 2.1.89 on have a signed manifest of checksums):

```sh
cd "$(mktemp -d)" && V=VERSION R=https://downloads.claude.ai/claude-code-releases
curl -fsSLO https://downloads.claude.ai/keys/claude-code.asc
gpg --show-keys --with-fingerprint claude-code.asc   # the fingerprint above, and only it
gpg --import claude-code.asc
curl -fsSLO "$R/$V/manifest.json" && curl -fsSLO "$R/$V/manifest.json.sig"
gpg --verify manifest.json.sig manifest.json         # "Good signature", that key
jq -r '.platforms | to_entries[] | "\(.key) \(.value.checksum)"' manifest.json
sha256sum ~/.local/share/claude/versions/$V          # must match the linux-arm64 line
```
**Auto-updates:** the native install updates itself, so the version in `installed.md`
goes stale and nobody checked the new one. To keep it pinned, set `"env":
{"DISABLE_AUTOUPDATER": "1"}` in `~/.claude/settings.json` (`claude doctor` then shows
auto-updates disabled) and update on purpose: ask, `claude update`, check, record.

Record it, e.g.:

```markdown
## claude-code VERSION, native installer (DATE)
- source: https://claude.ai/install.sh; manifest signature and SHA-256 checked
- installed: ~/.local/share/claude/, link ~/.local/bin/claude; auto-update off
- remove: rm -f ~/.local/bin/claude; rm -rf ~/.local/share/claude
```

**npm** (`@anthropic-ai/claude-code`) asks for Node.js 22 or later; trixie's `nodejs` is
20. Not tried; never with `sudo npm -g`.

## Which credential

**Recommended, to be verified:** give the phone a credential of its own that can be
revoked by itself, not the owner's personal login. For example an API key from the
Anthropic Console, made only for this phone, in its own workspace with a spending limit.
**Not yet checked:** how Claude Code on the phone takes it, how it is billed (apart from
a Claude subscription), and that deleting it stops access at once. Keep it outside the
user layer, readable by `phone` only.

## Log in with an account (over SSH from a laptop)

Run `claude` (or `claude auth login`), open the URL it shows in the laptop's browser, and
paste the code back. Check: `claude auth status`. Start it in `~` or a checkout: it reads
`~/CLAUDE.md`, which loads the manual (approve that import when asked).

## Battery: close it when not needed

**An open Claude Code session keeps mobile data's radio awake.** Measured on the phone
(2026-12-02, version 2.1.334, locked, screen off, data on, Wi-Fi off): its idle
connections send a TCP keepalive **every second** (`ss -tnpo`: `timer:(keepalive,…)`
restarting at 1 s), a packet each way, so the LTE radio never goes idle: about
**150 mA** standby instead of about **55 mA**, roughly 80 mA more (19 h instead of
about two days). For the two minutes it had no connection open, the current fell to the
floor within about 40 s. On Wi-Fi the cost is smaller (not measured).

So: **quit Claude Code** (`/exit`, or end its tmux window) when you're not using it,
above all on mobile data. An agent can say so to the user; it can't fix it from the
phone. The owner reports it upstream.

**Locked, it sleeps.** On battery the phone suspends 30 s after the screen goes off
while locked, and Claude Code stops with it until the next wake. To let it keep working
in the pocket, start it under an inhibit: `phonectl power inhibit --why claude -- claude`
(see AGENTS.md, "Long jobs"); only then, as it costs battery.

## Credentials

- `~/.claude/.credentials.json` (mode 0600), settings and history in `~/.claude/` and
  `~/.claude.json`. With `CLAUDE_CONFIG_DIR` set, in that folder.
- **Never** in git, in an image or in the user-layer export. They are outside the user
  layer; keep it that way (don't set `CLAUDE_CONFIG_DIR` inside `~/.config/lpl`, don't
  copy a token into a hook or script; use no `CLAUDE_CODE_OAUTH_TOKEN` there).
- The phone's disk is **not encrypted** yet: whoever has the phone can read them.
- A reflash removes them: log in again.

## Remove, or the phone is lost

On the phone: `claude auth logout` and `rm -rf ~/.claude ~/.claude.json`; the native
install: `rm -f ~/.local/bin/claude; rm -rf ~/.local/share/claude`; the apt one, as
root: `apt-get remove claude-code` and
`rm /etc/apt/sources.list.d/claude-code.list /etc/apt/keyrings/claude-code.asc`. Then
its entry in `~/.config/lpl/installed.md`, and commit.

**Lost phone:** you can't log it out from there. At once, from another machine: with a
credential of its own, delete that key in the Console (to be verified, above). With a
personal login, revoke Claude Code's authorization in your claude.ai account settings;
the official pages read here don't say how reliably that works on the server, and users
have reported gaps (not verified): if in doubt, contact Anthropic support, and change the
account's own sign-in security.

## After a reflash

A reflash removes Claude Code and its login. The apt install: `phonectl user import`
can reinstall `claude-code` only if apt knows its repository: redo the key and source
lines above first, or add them afterwards and run the import again. The native install
isn't in the export (its link in `~/.local/bin` points out of the user layer): install
it again as above, the version `installed.md` names, then log in.
