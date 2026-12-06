# Claude Code on the phone (optional, not installed)

**Only where `sudo` asks for a password** (ADR 0020): if `sudo -n true` succeeds as
`phone`, it is an older system where anything running as `phone` is root; don't install.

Installing needs root, so the user does it, not an agent. Official instructions:
<https://code.claude.com/docs/en/setup>. It needs a Claude subscription or Console
account, Wi-Fi, a correct clock, and about 360 MB of disk (read there 2026-11-29).

## Install: Anthropic's apt repository (ARM64, tried)

Tried on arm64 Debian trixie in QEMU on 2026-11-29 (version 2.1.326, `claude --version`
ran; no login, **not yet tried on a real phone**).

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

## Other ways

- **Native installer** (`curl -fsSL https://claude.ai/install.sh | bash`; no root,
  installs under `~/.local`, updates itself): in the same emulated test the download
  worked and the binary ran, but its `install` step had not finished after 14 minutes.
  That may be the emulation; not tried on a real phone.
- **npm**: the package asks for Node.js 22 or later; trixie's `nodejs` is 20. Not tried.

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

On the phone: `claude auth logout` and `rm -rf ~/.claude ~/.claude.json`; as root:
`apt-get remove claude-code` and
`rm /etc/apt/sources.list.d/claude-code.list /etc/apt/keyrings/claude-code.asc`.

**Lost phone:** you can't log it out from there. At once, from another machine: with a
credential of its own, delete that key in the Console (to be verified, above). With a
personal login, revoke Claude Code's authorization in your claude.ai account settings;
the official pages read here don't say how reliably that works on the server, and users
have reported gaps (not verified): if in doubt, contact Anthropic support, and change the
account's own sign-in security.

## After a reflash

`phonectl user import` can reinstall `claude-code` only if apt knows its repository:
redo the key and source lines above first, or add them afterwards and run the import
again.
