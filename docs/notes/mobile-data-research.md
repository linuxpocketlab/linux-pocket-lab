# Mobile data + SMS: research (2026-12-01)

Laptop and containers only; the phone was not touched. No recipe or package changes.

**Owner's direction (2026-12-01):** mobile data + SMS via ModemManager, SMS receive-only,
data on demand (off by default), and **"option B": no polkitd**: `phonectl` calls a root
helper through one sudo rule (the `first-start.py` pattern, ADR 0020/0021), if questions
1 and 2 come out right.

## Answers

**B as stated does not work: questions 1 and 2 both fail.**

1. `polkitd` is a hard **Depends** of trixie's `modemmanager` (1.24.0-1+deb13u1), also with
   `--no-install-recommends`. Mobian ships no ModemManager.
2. Without a running polkitd, ModemManager **refuses root too**: enable, disable,
   connect and scan fail. A modem that can't be enabled receives no SMS. Debian's unit also
   has `Requires=polkit.service`.
3. The kernel has the whole data path. "Failed to find a net port" was **neither a driver
   nor the SIM**: ModemManager had been installed on a running system, so its udev rules
   weren't applied to the existing `rmnet_ipa0`. It went away in the same session.
4. `qcom-modem-setup` selects the SIM's application on the modem. It failed only because
   there is no SIM. Keep it.
5. ModemManager gives a **static** address, gateway, DNS and MTU on a new link
   (`qmapmux0.N`). Our helper has to apply them; route metric above Wi-Fi's; DNS needs care.
6. A watcher as `phone` **can** get the new-SMS signal without any polkit grant. With
   Debian's defaults **every local user can read the SMS text**; a D-Bus drop-in fixes
   that. The modem's own storage probably doesn't survive a reboot (`rmtfs -r`).

## Recommendation (owner decides)

**"B with polkitd present but granting nothing".** Keep B's mechanism (root helper, one
sudo rule); install `polkitd` because ModemManager needs it, and deny everything to
everyone but root. polkitd always authorizes uid 0 before it reads any rule. Tested:

`/etc/polkit-1/rules.d/00-lpl.rules` (sorts before every other rules file):

```js
polkit.addRule(function(action, subject) {
    if (subject.user != "systemd-network")   // systemd's own rule stays
        return polkit.Result.NO;
});
```

`/etc/dbus-1/system.d/lpl-modemmanager.conf` (read for `phone`, nothing for other users):

```xml
<busconfig>
  <policy context="default">
    <deny send_destination="org.freedesktop.ModemManager1"/>
    <deny receive_sender="org.freedesktop.ModemManager1" receive_type="signal"/>
  </policy>
  <policy user="phone">
    <allow receive_sender="org.freedesktop.ModemManager1" receive_type="signal"/>
    <allow send_destination="org.freedesktop.ModemManager1" send_interface="org.freedesktop.DBus.Introspectable"/>
    <allow send_destination="org.freedesktop.ModemManager1" send_interface="org.freedesktop.DBus.Properties" send_member="Get"/>
    <allow send_destination="org.freedesktop.ModemManager1" send_interface="org.freedesktop.DBus.Properties" send_member="GetAll"/>
    <allow send_destination="org.freedesktop.ModemManager1" send_interface="org.freedesktop.DBus.ObjectManager"/>
    <allow send_destination="org.freedesktop.ModemManager1" send_interface="org.freedesktop.ModemManager1.Modem.Messaging" send_member="List"/>
  </policy>
  <policy user="root">
    <allow send_destination="org.freedesktop.ModemManager1"/>
    <allow receive_sender="org.freedesktop.ModemManager1" receive_type="signal"/>
  </policy>
</busconfig>
```

Keep `receive_type="signal"`: without it the file also blocks ModemManager's own calls to
polkitd, and root is refused again (found in the test).

- Without the rules file, Debian's build (`polkit=permissive`) gives the **active local
  session** (`phone`, agents included) send SMS, delete, connect, unlock and location
  with no password. SSH sessions get nothing.
- With it, ADR 0021's three sudo rules stay needed and nothing changes for `phone`. It
  also overrides NetworkManager's rule for group `sudo` (installed, NM masked).
- Cost: 6 packages beside `modemmanager` (`polkitd`, two polkit libs, `libduktape207`,
  `sgml-base`, `xml-core`), one more daemon, 8.8 MB in all.

**Option A** (polkitd with rules that grant `phone` the actions it needs): `phone` gets
`Device.Control` (connect, enable) and `Messaging` (delete, but also send) directly. A
root helper is **still needed** to set address, route and DNS, so A adds rights and
saves nothing. It would only be better if polkit could split send from delete; it can't.

Not recommended: our own ModemManager build with `-Dpolkit=no` (a custom package, and
upstream's no-polkit D-Bus file lets anyone control the modem); a dummy `polkitd`
package (the daemon asks at run time); `qmicli` without ModemManager (we'd write the
bearer and SMS handling ourselves).

A new passwordless sudo rule and polkitd need an ADR before building (AGENTS.md).

## Design sketch (for the build session)

- **Boot:** a root oneshot enables the modem (`mmcli -m any --enable`); ModemManager
  doesn't do it by itself, and SMS arrive only on an enabled modem. No bearer.
- **`phonectl data on|off|status`** → root helper. `on`: simple-connect with the APN and
  **`allow-roaming=no`** (the default is yes), then apply the bearer. `off`: disconnect,
  flush, `resolvectl revert`.
- **Apply** (values from `mmcli -b N`; iwd's default route offset is 300, so 1000 loses
  to Wi-Fi):

  ```sh
  ip link set qmapmux0.0 mtu $MTU up
  ip addr add $ADDR/$PREFIX dev qmapmux0.0
  ip route add default via $GW dev qmapmux0.0 metric 1000     # same with ip -6
  resolvectl dns qmapmux0.0 $DNS1 $DNS2
  resolvectl default-route qmapmux0.0 no                      # yes only without Wi-Fi
  ```

  `/etc/resolv.conf` stays resolved's stub; iwd keeps feeding resolved for `wlan0`;
  networkd matches only `en*` and `usb0`. Nothing there changes.
- **DNS and "Wi-Fi preferred":** resolved asks all default-route links **in parallel**,
  so two default-route links would send lookups over mobile data while on Wi-Fi. A small
  root watcher (`ip monitor route`) flips `default-route` when Wi-Fi comes or goes, and
  cleans up when the bearer drops (`Connected` = false, e.g. after suspend).
- **SMS:** a watcher as `phone` (systemd user side or session process) listens for
  `Messaging.Added(path, received=true)` and calls `phonectl notify` with **"New SMS"
  only**, never number or text, locked or not (simplest rule that meets the lock
  requirement). `Added` fires again for stored messages when the modem is enabled, so
  remember what was announced. Reading: `phonectl sms` as `phone`; delete: root helper.
- **Not covered:** inbound connections. `sshd` listens on all addresses, so with data on
  it is reachable from the carrier network (IPv6 especially); keys only, no firewall.

## Evidence

Containers: `debian:trixie` (removed afterwards). Phone image = the release rootfs built
2026-11-30 (`out/oneplus6/`), read with `debugfs`. Phone logs: the saved session-27
capture on the laptop (`~/lpl-debug-20261130-193925/phone-first/`, private).

### 1. Packages

`apt-get update` + `install -s`, arm64, with the image's `dpkg/status`, Debian and Mobian
sources and `lpl-mobian` pins:

```
$ apt-cache show modemmanager
Depends: libc6, …, libpolkit-gobject-1-0 (>= 0.99), libqmi-glib5, …, libsystemd0, polkitd
Recommends: libmbim-utils, libqmi-utils, usb-modeswitch
$ apt-get install -s --no-install-recommends modemmanager
  libduktape207 libpolkit-agent-1-0 libpolkit-gobject-1-0 modemmanager polkitd sgml-base xml-core
0 upgraded, 7 newly installed        (with Recommends: 12, the hand install of 2026-11-30)
```

`apt-cache policy`: only Debian offers `modemmanager`, `polkitd`; Mobian's trixie and
trixie-updates indexes (60 + 29 packages) hold no modemmanager, polkit, libmm, qmi or
mbim package. `libqmi-utils` and `libmm-glib0` are already in the image.

### 2. Authorization

Source (Debian's `modemmanager` 1.24.0-1+deb13u1):
- `debian/control:44` `polkitd` in Depends; `debian/rules:24` `-Dpolkit=permissive`.
- `meson.build:245`: "permissive" only sets the policy file's `allow_active` to `yes`.
- `src/mm-auth-provider.c:131-157`: always `polkit_authority_check_authorization`; **no
  uid 0 shortcut**; any error becomes "PolicyKit authorization failed" (`:88-94`).
- The shortcut is in polkitd: `polkitbackendinteractiveauthority.c:1135` (polkit 126),
  "uid 0, root, is _always_ authorized for anything", before the rules run.
- Reads are not checked: `mm-iface-modem-messaging.c:348` `handle_list` has no authorize
  call; D-Bus properties never do. The installed D-Bus policy (`…conf.polkit`) allows
  `Properties`, `ObjectManager` and `Messaging.List` to everyone.

Test: ModemManager with `--test-enable --test-no-udev --test-no-qrtr --no-auto-scan`, a
virtual modem (`Test.SetProfile`, plugin `generic`) fed by a fake AT port, a real system
bus; amd64, no logind (so no "active session"). A new SMS was simulated with `+CMTI`.

| Call | no polkitd | polkitd, Debian defaults | + `00-lpl.rules` + D-Bus file |
|---|---|---|---|
| root enable / scan / connect | **refused** (1) | allowed (2) | allowed (2) |
| root list, read SMS | no modem enabled | works | works |
| `phone` list, read SMS text | — | **works** | works |
| other user (`useradd -r`) read | — | **works** | refused (D-Bus) |
| `phone` disable, delete | refused (1) | refused (no session) | refused (D-Bus) |
| `Messaging.Added` seen by `phone` / other | — | yes / **yes** | yes / no |

```
(1) $ [root] mmcli -m 0 --enable
    error: couldn't enable the modem: '…Error.Core.Failed: PolicyKit authorization failed:
    'GDBus.Error:…ServiceUnknown: The name org.freedesktop.PolicyKit1 was not provided…''
(2) enable: "successfully enabled the modem". connect: passes authorization, then fails
    on the fake modem ("MobileEquipment.Unknown"); scan: "Unsupported".
```

Rules order, with a test rule `60-…` saying YES to all ModemManager actions: alone,
`phone` could disable the modem; with `00-lpl.rules` added, `phone` was refused ("not
authorized for '…Device.Control'") and root still enabled it. Not tested against a real
active logind session: check on the phone with `pkcheck`.

### 3. Kernel and the net port

`/boot/config-6.18-sdm845` (6.18.61-1): `QCOM_IPA=m`, `RMNET=m`, `QCOM_Q6V5_MSS=m`,
`QCOM_Q6V5_PAS=m`, `QRTR=m`, `QRTR_SMD=m`, `QRTR_TUN=m`, `WWAN=m`, `QCOM_QMI_HELPERS=m`,
`QCOM_RMTFS_MEM=m`, `QCOM_SYSMON=m`, `QCOM_PD_MAPPER=m`; `BAM_DMUX` off (older SoCs).
Modules `ipa`, `rmnet`, `qcom_q6v5_mss` are in the image. Phone, boot of 12:18:

```
ipa 1e40000.ipa: IPA driver setup completed successfully
ipa 1e40000.ipa: received modem running event
iwd[521]: udev interface=rmnet_ipa0 ifindex=3
[12739] ModemManager: creating modem with plugin 'qcom-soc' and '1' ports
[12741] ModemManager: couldn't create modem … Failed to find a net port in the QMI modem
[13018] udevadm trigger --subsystem-match=net --subsystem-match=qrtr --action=add
[13033] ModemManager (restarted): creating modem … '2' ports … successfully created
[13053] modem couldn't be initialized: … GW primary session index unknown
[13073] error initializing: Modem in failed state: sim-missing
```

The error is `mm-base-modem.c:1611-1615` (no net port grouped with the modem). The net
port joins it through `77-mm-qcom-soc.rules` (`SUBSYSTEM=="net", DRIVERS=="ipa"` →
`ID_MM_PHYSDEV_UID="qcom-soc"`), which udev only applies on an event after the install.
With the package in the image this shouldn't happen (to confirm on a clean boot).

**Correction to session 27:** Wi-Fi dropped 0.2 s after that
`udevadm trigger --subsystem-match=net` (iwd logs the udev events, then `wlan0` is
deauthenticated "by local choice" at 13018.4; `ath10k … -110` at 13021.5), before
ModemManager probed again (13020.3) or was restarted (13026.9). So the trigger is the
likely cause, not the modem stack (inference). Don't trigger `net` on a live phone.

Also seen, effect unknown: `couldn't reset QMI port 'qrtr0' with data interface
'rmnet_ipa0': … /dev/qrtr0: No such file`.

### 4. qcom-support-common and qcom-modem-setup

- `qcom-support-common` 0.3.3 (Mobian) is an empty metapackage (docs only). It already
  depends on `rmtfs`, `tqftpserv`, `protection-domain-mapper`, `qrtr-tools`,
  `libqmi-utils`, `qcom-phone-utils`.
- `qcom-modem-setup` is in **`qcom-phone-utils`, Debian's** package (0.4.2). Unit:
  oneshot, `Before=` and `WantedBy=ModemManager.service`, so it runs only with MM.
- `/usr/bin/qcom-modem-setup`: finds the modem (`qrtr://0`), waits `sim_wait_time=1` s,
  **exit 4 "No sim detected"** (lines 61-65); else activates the USIM application
  (`--uim-change-provisioning-session`, line 88), then sets the GNSS engine lock to `mt`
  and enables NMEA (lines 92-94).
- ModemManager 1.24 reads that session but has no call that activates one
  (`mm-modem-helpers-qmi.c:2917` only reports "unknown"). Whether this modem activates
  it by itself is unknown. Keep the script; add `SuccessExitStatus=4` in a drop-in so a
  phone without SIM isn't `degraded`.

### 5. Bearer

- IPA is always rmnet-multiplexed (`mm-port-qmi.c:1194`), multiplex is required by
  default on it (`mm-bearer-qmi.c:2439-2447`); the link is `qmapmux<modem>.<mux>`
  (`:2475`). MM creates it and brings `rmnet_ipa0` up; it sets **no address**.
- Raw-IP link → method **static** (`mm-bearer-qmi.c:2018-2025`); address, prefix,
  gateway, DNS 1+2, MTU from QMI (`get_ipv4_config`, `:833-912`; IPv6 likewise).
  No DHCP client is needed.
- `allow-roaming` defaults to TRUE (`libmm-glib/mm-bearer-properties.c:1084`).
- `iwd.config(5)`: `RoutePriorityOffset` default 300; `NameResolvingService=systemd` is
  what we set. `systemd-resolved.service(8)`: queries go to all links with the best
  matching domain / default route in parallel. Image: `/etc/resolv.conf` →
  `stub-resolv.conf`, `hosts: files dns`.

### 6. SMS

- Signal and text: table in 2. The signal carries only the object path and a flag; the
  text is a property of the SMS object.
- Storage on QMI modems: `SM` (SIM) and `ME` (modem) (`mm-broadband-modem-qmi.c:7582-7600`).
  Default: the modem's current route if it has one, else `ME`
  (`mm-iface-modem-messaging.c:944-965`, `:1042-1060`). Messages stay until deleted;
  nothing deletes them automatically.
- **`rmtfs -r`** (Debian's unit, our images): writes to the modem's file system go to a
  RAM copy and `storage_sync` does nothing (rmtfs 1.1, `storage.c:224-255`). SMS stored in
  `ME` would then be lost at a reboot (inference: depends on where the firmware keeps
  them). Prefer `SM` if the test confirms it; **don't** make the modem partitions
  writable for this (IMEI and radio data).

## Open questions (phone + SIM)

1. Clean boot with `modemmanager` in the image: modem created with 2 ports, no manual step?
2. With a SIM: does `qcom-modem-setup` succeed, and is it needed? SIM PIN: switch it off,
   or does `phonectl` have to ask for it (owner)?
3. Registration on LTE; APN; IPv4 / IPv6; `qmapmux0.0` comes up and passes traffic with
   the commands above; the `/dev/qrtr0` warning.
4. Do SMS arrive on 4G without voice, with this carrier (ADR 0004)? Long (multipart) SMS?
5. Storage in use (`mmcli -m any --messaging-status`), capacity, and what survives a
   reboot.
6. Battery drain with the modem enabled; data after suspend; does an SMS wake the phone
   (don't assume it)?
7. Wi-Fi, sound and CrashDump count with the modem active (the modem DSP runs Wi-Fi too).
8. `pkcheck` as the active session: every ModemManager action refused.

### Answers on the phone (2026-12-01, session 34)

First-boot image of `227fcf5` flashed, then the MTU fix (`5441f69`) synced. SIM: a prepaid
LTE SIM (an MVNO on a national network; its home operator differs from the network's), PIN off.

1. **Yes.** On a clean boot (two boots without a SIM, two with one) ModemManager created the
   modem with `qrtr0 (qmi)` and `rmnet_ipa0 (net)`, plugin `qcom-soc`, no manual step.
   Without a SIM: `failed (sim-missing)`, `qcom-modem-setup` exit 4, no failed unit.
2. **`qcom-modem-setup` succeeds with the SIM** (exit 0: "Selecting A0:00:00:00:87:10:02…
   on slot 1", GNSS lock, NMEA). Whether it is needed: not tested (not run without it).
   The modem **reports the PIN attempts** (`sim-pin (3)`, `sim-puk (10)`), so `sim unlock`
   can work on this modem. It also shows `lock: sim-pin2` and `enabled locks:
   fixed-dialing` (the SIM's own settings; nothing failed because of them).
3. **LTE, home, 78 %.** APN: the carrier's settings pages are gone (404); the network attached the
   SIM with **the carrier's APN** (initial bearer), and data works with it. IPv4
   (a /30, CGNAT `10.x`) **and IPv6** (/64), two DNS servers each, MTU 1500 from the network.
   `qmapmux0.0` comes up at **MTU 1496** (rmnet's 4-byte header under `rmnet_ipa0`'s 1500);
   the kernel refuses 1500, so the first `data on` failed: fixed, the helper keeps the
   link's own MTU. Then: connect in about 1 s, routes metric 2048, HTTPS over IPv4 and
   IPv6, DNS on the mobile link; Wi-Fi on → both default routes and DNS move to Wi-Fi
   (305 < 2048), data stays up underneath; `data off` removes the link and routes. Bearer
   `roaming: forbidden` (roaming off). The `/dev/qrtr0` warning: not looked at.
4. **SMS on LTE: yes** (no voice set up; `ue mode csps-1`). "New SMS" without content,
   `sms list` / `read` as `phone`, the text correct (owner). Long SMS: not tested.
5. **Storage:** `sm` and `me` supported, `sm` accepted as default. **But an ordinary SMS
   isn't stored anywhere:** its storage is `unknown`, and after a restart the modem listed
   nothing. The modem's WMS routes (`qmicli -p -d qrtr://0 --wms-get-routes`): classes 0–2
   → `uim`, store-and-notify; class 3, **class `none`** (ordinary SMS) and cdma →
   storage `none`, **transfer-only**. ModemManager's default storage only reaches the
   class 0–2 routes. So received SMS live only in ModemManager until a restart (of it or
   the phone). Capacity: not checked.
6. **Suspend** (s2idle, 86 s, data on): the modem stayed enabled and connected, data worked
   after the resume (no reconnect needed for that), Wi-Fi came back and took the route and
   DNS again. An SMS sent during the sleep **did not wake the phone** (the Power key did);
   it arrived right after the resume. Battery drain: not measured.
7. Wi-Fi worked with the modem registered and with data on (also after a resume); the test
   sound played with the modem active. No CrashDump during the session (about 50 min, four
   boots).
8. **Yes:** `pkcheck` for `phone`'s active session (sway, seat0) refused all four
   ModemManager actions and the logind / systemd ones checked (exit 1); root allowed;
   `mmcli --enable` as `phone` denied by D-Bus; `nobody` can't read ModemManager.

**Owner to decide:** the recommendation above; any process as `phone` (agents too) can
read SMS, including 2FA codes (a separate agent user would change that); roaming off by
default; a firewall for inbound connections on mobile data.
