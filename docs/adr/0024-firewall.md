# 0024 — Firewall: nftables, inbound deny by default

- Status: accepted (owner, 2026-12-01: left the choice to the planning chat; text written by the planning chat)
- Date: 2026-12-01
- Implements the "firewall deny-by-default" principle in docs/CONTEXT.md; required by ADR 0023

**Context:** there is no firewall in any image. `sshd` listens on all addresses (keys only).
With mobile data on (ADR 0023) the phone gets an address on the carrier's network, often a
public IPv6 address, so SSH would be reachable from the internet. The same holds today on
any Wi-Fi the phone joins.

**Decision:** `nftables` (Debian package, kernel firewall, no daemon: `nftables.service`
loads `/etc/nftables.conf` once at boot) in all images, with one table `inet lpl`:

- **input: policy drop.** Accept: `lo`; `ct state established,related`; drop `invalid`;
  ICMP and ICMPv6 (IPv6 needs neighbour discovery; echo rate-limited); DHCP client replies
  (UDP 67→68, DHCPv6 547→546) so iwd and networkd get addresses.
- **SSH (22) only on** `usb0`, `wlan*` and `en*` (the VM's network). The pairing port 2223
  (ADR 0022) and the DHCP server only on `usb0`.
- **Nothing inbound on any other interface**, in particular the mobile data links
  (`qmapmux*`, `rmnet*`). Interfaces are named by pattern, not by device, so the rules stay
  hardware-agnostic.
- **forward: policy drop** (no tethering). **output: accept.**
- `phonectl firewall status [--json]` (loaded or not, the rule set's checksum). `phonectl
  data on` refuses while the table isn't loaded.
- **Applying to a running phone** (`make sync TARGET=phone`): check with `nft -c` first;
  load with an automatic revert after 60 s unless the sync's SSH connection confirms it
  still gets through (so a bad rule can't lock the laptop out over Wi-Fi or USB).
- Tests: smoke check that the table is loaded after boot; a network namespace check that a
  connection to port 22 from an interface named like a mobile link is dropped and from
  `en*` / a `usb0`-named veth is accepted; `check-oneplus6` checks the file is in the image.

**Consequences:**
- SSH over Wi-Fi keeps working as today (the owner uses it); on public Wi-Fi it is
  reachable by others on that network, keys only. Revisit for release images: SSH on USB
  only, or Wi-Fi SSH as an opt-in.
- A new service on the network path in Wi-Fi and USB networking: watch for side effects
  on the flaky USB network (TASKS) and iwd's DHCP; a rule that blocks either is a bug.
- Anything that later wants inbound connections (e.g. dock mode, wayvnc stays on
  localhost) needs a rule and a line in this ADR.
- Outbound is open: an agent or app can still reach anything. Outbound filtering is not
  planned.

**Built** (2026-12-01, session 29; notes by the builder, VM-tested, not on a phone):
- `phonectl firewall status`: the kernel's rules can only be read as root, and no new
  passwordless `sudo` rule was added. A drop-in on `nftables.service` records "loaded +
  checksum" in `/run/lpl-firewall.json` after every load, reload and stop; `phone` reads
  that (`"source": "record"`), root asks the kernel. **Limit:** a change made by hand
  with `nft` as root doesn't show in the record. `data on` (ADR 0023) runs through a
  root helper, so it checks the kernel.
- Checksum: SHA-256 of `nft -s list table inet lpl` (no counters).
- The trial (`/usr/share/lpl/firewall.py try|confirm`): the revert is a systemd timer set
  before the rules load; the previous rule set (all tables) comes back; the new file
  reaches `/etc/nftables.conf` only on confirm, so a restart also undoes an unconfirmed
  trial. The confirming connection never shares an SSH ControlMaster connection.
- `make sync-local` (on the phone itself) confirms at once: no connection to test.
- A target without the `nft` program: the sync skips the firewall and says so.
- The file replaces only the table `inet lpl`; stopping `nftables.service` still removes
  every table (Debian's unit).
- Expected side effect, not tested: answers to multicast name lookups (LLMNR, mDNS) are
  inbound traffic and are dropped, so LAN names resolved only that way won't resolve.

