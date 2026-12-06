# 0023 — Mobile data and SMS: ModemManager, polkitd that grants nothing, one root helper

- Status: accepted (owner, 2026-12-01: left the choice to the planning chat; text written by the planning chat)
- Date: 2026-12-01; amended 2026-12-03 (reconnect after a drop, session 40)
- Details ADR 0004 (data + SMS via ModemManager); keeps ADR 0020/0021 (no new rights for `phone`)
- Evidence: [docs/notes/mobile-data-research.md](../notes/mobile-data-research.md) (session 28)

**Context:** mobile data and SMS (mainly for 2FA) are a must-have before launch. The owner chose:
receive-only SMS, data on demand (off by default), and `phonectl` calling a root helper
through one sudo rule, with no polkit. The research showed the last part can't work as stated:
Debian's `modemmanager` has a hard `Depends: polkitd`, and without a running polkitd
ModemManager refuses root too. With polkitd and Debian's defaults (`polkit=permissive`), the
active local session (`phone`, agents included) could send SMS, connect, unlock the SIM and
read the location without a password, and every local user could read SMS text.

**Decision:**

1. **Packages** (device images; the VM images get them too, so the smoke tests can use
   ModemManager's test mode): `modemmanager` with `--no-install-recommends` (adds `polkitd`,
   two polkit libraries, `libduktape207`, `sgml-base`, `xml-core`; about 9 MB). Nothing from
   Recommends (`usb-modeswitch`, `libmbim-utils`, `libqmi-utils` is already in).
2. **polkitd grants nothing.** `/etc/polkit-1/rules.d/00-lpl.rules` returns `NO` for every
   subject except `systemd-network` (systemd's own rule keeps working). So nothing needs
   polkit's setuid password helper: every image takes the setuid bit off
   `polkit-agent-helper-1` with `dpkg-statoverride` (owner, review of part 1). polkitd authorizes
   uid 0 before any rule, so root keeps working; `phone` gets no new right, and ADR 0021's
   three sudo rules stay. The file name sorts first so no package rule can grant more. A
   smoke check proves `phone` is refused a ModemManager action and a logind action.
3. **D-Bus drop-in** `/etc/dbus-1/system.d/lpl-modemmanager.conf` (text in the note): only
   root and `phone` may talk to ModemManager; `phone` only reads (properties, object
   manager, `Messaging.List`) and receives its signals. Keep `receive_type="signal"` in the
   deny lines, or ModemManager's own calls to polkitd are blocked.
4. **One root helper**, `/usr/share/lpl/modem.py`, behind **one new passwordless sudo
   rule** with a fixed list of argument forms (as `first-start.py`); the helper checks its
   arguments again. Everything that changes the modem or the network goes through it:
   data on/off, roaming on/off, APN, delete an SMS, unlock the SIM. Its settings (APN,
   roaming) live root-owned in `/var/lib/lpl/modem.conf`.
5. **Modem at boot:** a root oneshot enables the modem (SMS arrive only on an enabled
   modem); no data connection. `qcom-modem-setup` stays, with a drop-in
   `SuccessExitStatus=4` so a phone without SIM isn't `degraded`.
6. **Data on demand, off by default.** `phonectl data on` = connect with the stored APN and
   **`allow-roaming=no` unless roaming was switched on**, then apply ModemManager's static
   address, route (metric 2048, so Wi-Fi at 300 and wired links at 1024 win; 1000 until
   the owner's review of part 1), MTU and DNS (`resolvectl`, the link
   is not a DNS default route while Wi-Fi is up). A small root service runs **only while
   data is on** (started by `data on`, stopped by `data off`): it flips the mobile link's
   DNS default route when Wi-Fi comes or goes, and cleans up when the connection drops
   (e.g. after suspend). No permanent new daemon.
7. **SMS: receive only.** A watcher in the session, as `phone`, listens for
   `Messaging.Added` and calls `phonectl notify` with **"New SMS" only**, never number or
   text, locked or not; it remembers what it announced (stored messages are announced again
   when the modem is enabled). Then it runs the `on-sms` hook (ADR 0004) with the message
   id. Reading: `phonectl sms` as `phone`; deleting: through the helper. No sending.
   **Storage: SIM (`SM`) preferred**, because the modem's own storage (`ME`) probably
   doesn't survive a reboot with `rmtfs -r`; to be confirmed on the phone. Don't make the
   modem partitions writable for this.
8. **SIM PIN:** for the first test on the phone, the owner switches the PIN off (in another
   phone). Before launch: `phonectl sim unlock` asks for the PIN in the terminal, shows the
   attempts left, and **never retries by itself** (three wrong PINs need the PUK). A locked
   SIM at boot → a notification "SIM locked".
9. **Verbs** (all with `--json` where they report state): `phonectl modem status`,
   `phonectl data on|off|status`, `phonectl data roaming on|off`, `phonectl data apn NAME`,
   `phonectl sms list|read ID|delete ID`, `phonectl sim unlock`. A data toggle in quick
   settings. Agent manual and architecture map updated with them.
10. **No mobile data without the firewall** (ADR 0024): `data on` refuses while the
    firewall isn't loaded.
11. **Never `udevadm trigger --subsystem-match=net` on a live phone**: it dropped Wi-Fi in
    the owner's hand test (note, section 3).

**Consequences:**
- `phone` has no new rights: it can read SMS and modem state, nothing else. **Any process
  as `phone`, agents included, can read SMS (2FA codes).** Accepted until agents get their
  own user account (TASKS: before agents run unattended); that account gets **no** SMS
  access.
- One more daemon (polkitd, started on demand) and one more passwordless sudo rule, both
  narrow. If polkit is ever wanted for other reasons, ADR 0021's rules can be revisited;
  until then the deny rule is the policy.
- Data stays off until switched on, so standby drain is the modem's idle cost only (to
  measure on the phone).
- The VM can test most of it (ModemManager test mode with a virtual modem, as in the
  research). LTE, real SMS, storage across reboots, battery and suspend need the phone and
  a SIM (open questions in the note).
- Trim step: keep `modemmanager`, `polkitd`, `qcom-phone-utils`, `rmtfs`, `tqftpserv`,
  `protection-domain-mapper`, `qrtr-tools`, `libqmi-utils`.

**Built, part 1** (2026-12-01, session 30: points 1–6, 9 without the `sms` and `sim`
verbs and the toggle, 10, 11; notes by the builder, tested in the VM against a virtual and
a mock modem, never on a phone or with a SIM):
- The packages are in `rootfs.yaml`, so in every image, the arm64 QEMU one too.
- The sudo rule: `data on|off`, `roaming on|off`, `apn NAME` (a regular expression; the
  helper checks again). The helper's other commands (`boot`, `run`, `cleanup`) are
  systemd's and not in the rule.
- `lpl-mobile-data.service` does the connecting itself, so data is on exactly while it
  runs, and whatever stops it disconnects and cleans the link. It `BindsTo=` nftables:
  stopping the firewall switches data off before the rules go, a restart reconnects. It
  also ends if the table disappears, or roaming starts with roaming off.
  `KillMode=mixed` (session 42): a stop signals `modem.py` only, which ends its `ip` /
  `nft monitor` itself; with the default the monitors got the SIGTERM too, and one dying
  first was recorded as why data ended ("ip monitor stopped", a flaky `make test`).
- **Reconnects after a drop** (amended 2026-12-03, session 40): the network detaches the
  phone now and then (`detach-with-reattach-lte-nw-detach`, several times a day on the
  OnePlus 6). The service then stays: it takes the dead link's settings off and connects
  again after 5, 15, 30, 60 s, then every 2 min, until it is back or data is switched off.
  Meanwhile `data status` says `reconnecting` (`connecting` true, the tile shows
  "connecting"). The firewall going, the APN removed or roaming with roaming off end it as
  before. The waits don't run while the phone sleeps: a drop seen at a resume reconnects
  5 s later. A changed APN or roaming setting still reconnects by a restart.
- "DNS follows Wi-Fi" is built as: the mobile link is a DNS default route only while no
  other link has a default route with a metric below the mobile route's. (Part 1 used
  1000, which ranked wired links below mobile data; fixed in part 2 with 2048.)
- `lpl-modem-enable.service` is `Type=exec`, so waiting for a slow modem doesn't hold up
  the boot; it gives up after 180 s. It runs at boot and when ModemManager restarts,
  **not after a resume**. Whether the modem is still enabled then is unchecked (it matters
  for SMS).
- A bearer on an interface named `usb*`, `wlan*`, `en*`, `eth*` or `lo` is refused: the
  firewall lets SSH in on some of those.
- polkitd brings a setuid helper (`polkit-agent-helper-1`) that checks a password for
  any local user, without `sudo`'s rate limit (`su` allows the same already). Its setuid
  bit is removed since part 2; `su` is a task (TASKS: the agents' account).
- `ModemManager.service` `Requires=polkit.service`: restarting polkitd restarts
  ModemManager, which drops the connection.

**Built, part 2** (2026-12-01, session 31: points 7, 8, the `sms` and `sim` verbs of 9 and
the quick-settings toggle; notes by the builder, tested in the VM against a virtual and a
mock modem, never on a phone or with a SIM):
- The watcher is `phonectl sms watch`, started by sway, one per session, ending with it.
  It also shows "SIM locked" (once per boot and lock, dismissed once unlocked).
- Message numbers change when the modem is enabled again and start over when ModemManager
  restarts (seen with the real daemon in test mode). So "announced" is remembered by a
  hash of sender, time and content, in `~/.local/state/lpl/modem-notices.json` (0600, the
  last 1000). Two messages identical in all of these count as one.
- Messages found together get **one** "New SMS"; the `on-sms` hook runs for each. The two
  notifications stay until tapped (a mako rule): they arrive while the screen is dark.
  The first session with a SIM that already holds messages announces them, and runs the
  hook for each of those old ones (changed below).
- A long message is announced when all its parts are there; one with a part missing never.
- Storage: after enabling, the boot helper sets `SM` as the default (on the virtual modem
  that became `AT+CPMS="SM","SM","SM"`; what the phone's QMI modem does with it is
  unchecked). Messages already in `ME` stay there. Nothing deletes: a full SIM takes no
  more.
- `sms read` and `list` strip control and text-direction characters; `--json` escapes.
- `sim unlock` runs only in a terminal, sends once, doesn't handle PUKs, and afterwards
  starts the boot-time enable again. A modem may not report the attempts left
  ("unknown").
- **What the sudo rule now lets any process as `phone` do** (agents included), beyond
  reading: **delete SMS** (point 4 asks for it), and **try SIM PINs** through the helper,
  so three wrong tries lock the SIM to its PUK. The helper can't tell the owner from
  another process of `phone`. The agents' own account must get neither.
- Quick settings tile `data` (`device.conf quick_tiles`, hidden without a modem): "on",
  "connecting", "off", or why (`data status --json`, `why`).

**Changed after part 2** (planning chat's decisions, 2026-12-01, session 32; they narrow
points 7 and 8; tested in the VM against a virtual and a mock modem):
- **`sim unlock` never takes the last attempt**, so `phonectl` can't lock a SIM: with one
  attempt left `modem.py` refuses ("one try left: unlock it in another phone").
- **The watcher's first run** (no record of announced messages yet): all stored messages
  are marked as seen, one notification "N stored SMS" (no content), no `on-sms` hooks.
  Later runs as before.

Builder's notes on these:
- `modem.py` **also refuses when the modem doesn't report the attempts left** (that try
  could be the last). On such a modem `sim unlock` never works; whether the phone's modem
  reports them is unchecked. `phonectl` refuses the same cases before asking for the PIN.
- The guarantee relies on ModemManager's count being current after a wrong PIN (so far
  only the mock's).
- The first run waits until the modem is enabled (a disabled one lists no messages) and
  until every message can be read. A "SIM locked" notice before that doesn't count as it.
- N counts the received, complete messages in **all** storages, the modem's own too. With
  none there is no notification. It stays until tapped, like the other two.
- Removing `~/.local/state/lpl/modem-notices.json` makes the next look a first run again.

**On the phone** (2026-12-01, session 34; a prepaid LTE SIM, PIN off; details in the note's
"Answers on the phone"; notes by the builder):
- Works as built: clean boot finds the net port, the boot enable, data on/off with IPv4 +
  IPv6, routes and DNS moving to Wi-Fi and back, roaming forbidden on the bearer, "New SMS"
  without content, `sms list|read`, polkit refusing `phone`'s active session.
- **Fixed:** rmnet makes `qmapmux0.0` with MTU 1496 and refuses the network's 1500; the
  helper now never raises the link's MTU (`5441f69`, new check).
- **Point 7's "storage: SIM" doesn't hold for ordinary SMS.** The modem routes class-less
  messages transfer-only, storage none; setting `SM` as default changes only the class 0–2
  routes. Received SMS live in ModemManager only and are **gone after a restart**. Options
  for the owner: set the class-`none` route to `uim` store-and-notify at boot
  (`qmicli --wms-set-routes`, all six routes at once; untested whether the modem keeps it
  and what ModemManager does with it), or accept that and say so (the `on-sms` hook gets
  each message once).
- **Resume:** the modem stays enabled and data stays connected (one 86 s suspend), so no
  re-enable is needed for that. An SMS doesn't wake the phone: it arrives at the next wake.
- The modem reports the PIN attempts, so `sim unlock` isn't refused on this modem for want
  of a count.

**Changed after the phone test** (planning chat's decision, 2026-12-01, session 35; it
replaces point 7's "storage: SIM" and the `qmicli --wms-set-routes` idea; VM-tested
against the virtual modem, not yet on the phone):
- **Received SMS are kept in `phone`'s store**, `~/.local/share/lpl/sms/` (folder 0700,
  one file `ID.json` per message, 0600, written atomically: `time`, `number`, `text`).
  The watcher saves each received message once complete (a long one: all its parts),
  then has the helper delete the modem's copy. The notification stays "New SMS" only;
  the `on-sms` hook gets the store's ID.
- `phonectl sms list|read ID|delete ID` work on the store; `delete` needs no root.
- First run: the messages already on the SIM or modem go into the store the same way,
  with one notification "N stored SMS" and no hooks.
- `phonectl user export` leaves the store out.

Builder's notes on these:
- **Order:** save (file and folder `fsync`ed), record the message's hash, then delete on
  the modem, then notify and run the hook. If the delete fails (the helper, the modem),
  the copy stays on the modem and the next look tries again; the hash record (and the
  store itself, for a stop between saving and recording) keeps it from being saved
  twice. What is saved but not yet told is in the record too (`announce`), so a missing
  notification daemon or a watcher restart only delays "New SMS" and the hooks.
- **IDs** count up from 1 and are never given again, even after a delete
  (`.last-id` in the store). ModemManager's own numbers are used only for the delete.
- The record moved to the key `saved` in `~/.local/state/lpl/modem-notices.json`; an
  older file (`sms`) counts as none, so **on a phone with the old watcher the first run
  comes again**: what is on the SIM or modem then moves into the store, with "N stored
  SMS".
- The first run **deletes** those messages on the SIM too (they're in the store). The
  SIM's own storage stays the default for classes that use it; it no longer fills up.
- Only the watcher saves, so only a running session (sway) does: without one, messages
  wait in ModemManager, which loses ordinary ones at its restart (as before).
- A binary message keeps its bytes as `data` (hex) beside `"text": null`.
- `phonectl sms delete` deletes the file only; the modem's copy is gone already. The
  helper's `sms delete` (still in the sudo rule) is now the watcher's.
- The store is plain files: any process of `phone` (agents included) can read them, as
  it could read ModemManager before (Consequences). Another user can't (tested).

**On the phone** (2026-12-02, session 35; synced over Wi-Fi, a prepaid LTE SIM):
- The phone's ordinary SMS have **no storage** (`Storage` 0): only ModemManager holds
  them, and its delete fails ("Couldn't delete 1 parts from this SMS"). So the watcher
  deletes only messages that are in a storage (SIM, modem); the others are just marked
  done, and ModemManager drops them at its next restart (seen: none listed after it).
  Found on the phone, fixed the same session.
- ModemManager listed one received SMS **twice** (same time, sender, text): saved once.
- Works: first run (1 message, "1 stored SMS"), a normal and a long SMS (170 characters,
  two parts, saved as one) each with "New SMS", no content in sway.log, the record, the
  notifications or the journal; after a restart all three are still in the store,
  unchanged, nothing announced again; another user can't list the folder.
