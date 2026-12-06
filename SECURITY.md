# Security

## Reporting a problem

Please **don't open a public issue** for a security problem. Report it privately:

1. **First choice:** GitHub's private vulnerability reporting: this repository's
   **Security** tab → **Report a vulnerability**.
2. If you can't use that: e-mail
   [linuxpocketlab@antropotech.com](mailto:linuxpocketlab@antropotech.com).

Say what is affected (image, `phonectl` verb, file), how to reproduce it, and what an
attacker gains. You'll get an answer within a week; this is a small volunteer project.
Please give us a reasonable time to fix it before you publish.

## What is supported

The current `main` branch and the newest OnePlus 6 pre-release (the
`oneplus6-release-…` assets under Releases, built and checked by CI). Older pre-releases
get no fixes: flash the newest. Images you built yourself: build again from `main`.

## Known limits (not bugs, but good to know)

- **No disk encryption yet.** Whoever has the phone can read its data; the PIN only
  locks the screen.
- **Development images are for your desk.** Your own builds carry your laptop's SSH key
  (for `phone` and root) and the PIN `1234`. The release variant has neither
  ([ADR 0022](docs/adr/0022-release-image.md)).
- **The PIN:** at least 6 digits on a release image (own builds: `1234` until you
  change it). The lock screen slows guessing down after 3 wrong tries,
  but a program already running as user `phone` can test passwords faster
  ([ADR 0020](docs/adr/0020-agent-context-user-layer.md)). `sudo` therefore asks for
  root's password, not the PIN.
- **Agents run as user `phone`.** They can do what that user can: read its files,
  control Wi-Fi, suspend or restart the phone. A separate account for agents is planned
  before agents run unattended.
- **Remote access** is SSH with keys only. On a release image the keys live in a file
  only root can change (`phonectl ssh import` / `pair` ask for the admin password);
  pairing listens on the USB link only, for 10 minutes and one key. The remote screen
  (`wayvnc`, development images only) listens on 127.0.0.1 and is reached through an
  SSH tunnel.
- **Firewall:** inbound is denied by default
  ([ADR 0024](docs/adr/0024-firewall.md)). SSH is reachable over USB, Wi-Fi and wired
  links, so on a public Wi-Fi others on that network can reach it (keys only). Outbound
  traffic is not filtered.
- **Updates** come from Debian (`trixie-security`) and Mobian with `apt`; the kernel is
  pinned to a version tested on the phone ([ADR 0013](docs/adr/0013-mobian-repo-device-packages.md)).
