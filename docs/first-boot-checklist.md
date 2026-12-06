# OnePlus 6 — first-boot checklist

Status: **partly run on the phone, 2026-11-28** (over SSH on Wi-Fi, because USB
networking fails: section 0). Empty results are not done yet.
Work top to bottom: each check needs the ones before it. Fill the *Result* column
(ok / fail + one line), commit the file, and move details into STATUS.md.

**Before flashing: start the arm64 workflow by hand (workflow_dispatch, builds and checks
both OnePlus 6 images) and confirm it is green; never flash an image that wasn't built
and checked by CI** (runbook step 0; the weekly run checks only the locked image).

**Images from ADR 0020 on** (2026-11-29, evening) have no passwordless `sudo`: run the
`P sudo …` commands below as root from the laptop (`ssh root@10.66.0.1 '…'`).

Image: `lpl-enchilada-firstboot.*` (`lock_on_start=no`: autologin goes straight to the
terminal), flashed as in [flashing-oneplus6.md](flashing-oneplus6.md) step 5. Shorthand:
`P` = run on the phone over SSH, `H` = run on the dev host.

## 0. SSH over USB — the way in

> **2026-11-28:** failed on the first image (the kernel's built-in `g_ether` held the USB
> controller); **works on the `1008c2d` image**: `usb-gadget.sh` releases it (laptop:
> `1d6b:0104`, `cdc_ether`, `enx…`; the laptop keeps its own default route). Without
> USB: `phonectl wifi connect SSID` on the phone, `ip -br addr show wlan0`, then
> `ssh phone@<that address>`. After a reflash the host key changes:
> `ssh-keygen -R 10.66.0.1`.

The phone is a USB ethernet gadget (CDC-ECM): **phone `10.66.0.1`**, the host gets
`10.66.0.2`–`.9` by DHCP from the phone (systemd-networkd, `10-usb0.network`). No
default route or DNS is offered, so the host keeps its own internet. Keys only: the key
`make image-oneplus6*` injected (`~/.ssh/id_ed25519.pub` or `id_rsa.pub` of whoever built).
Tested in the dev VM only (session 12): with `dummy_hcd` as a fake USB controller the
gadget came up, `usb0` got 10.66.0.1 and the "host" side a DHCP lease 10.66.0.9, with
no route or DNS. **Unverified on the phone** (dwc3 role, host side).

```sh
H$ dmesg -w                  # plug in: "cdc_ether … CDC Ethernet Device", name enx…
H$ lsusb | grep 1d6b:0104    # "Linux Foundation Multifunction Composite Gadget"
H$ ip -br addr | grep enx    # expect 10.66.0.x/24 (NetworkManager on the host does DHCP)
#  no address? set one by hand (interface name from the line above):
H$ sudo ip addr add 10.66.0.2/24 dev enxXXXXXXXXXXXX && sudo ip link set enxXXXXXXXXXXXX up
H$ ping -c3 10.66.0.1
H$ ssh -o StrictHostKeyChecking=accept-new phone@10.66.0.1
```

Remote screen (VNC) over the same SSH: wayvnc is in the first-boot image (not in the
locked user image: there `sudo apt install wayvnc` first, ADR 0015) but off; it listens on
the phone's localhost only, so SSH's key login is the only way in (no VNC password, no
network port):

```sh
H$ ssh phone@10.66.0.1 phonectl vnc on        # built-in screen; or: phonectl vnc on HDMI-A-1
H$ ssh -N -L 5900:localhost:5900 phone@10.66.0.1   # keep open; 5900 busy here? use -L 5901:…
H$ vncviewer localhost:5900                    # any VNC viewer (e.g. TigerVNC, Remmina)
H$ ssh phone@10.66.0.1 phonectl vnc off
```

Fallbacks when 10.66.0.1 doesn't answer:
- IPv6 link-local (works without DHCP or an IPv4 address):
  `ping -6 ff02::1%enxXXXX` lists the phone's `fe80::…`, then `ssh phone@fe80::…%enxXXXX`.
- Nothing at all on USB: the screen shows kernel and systemd messages (`console=tty0`);
  photograph them. Serial console (`ttyMSM0`, 115200) needs the phone opened (Mobian
  wiki has a picture of the debug UART pads).

## 1. Checks

| # | Check | Command (P = phone, H = host) | Expect | Result |
|---|---|---|---|---|
| 1 | Boot | screen | kernel log, then systemd; no "Dropping to a shell". First boot: droid-juicer copies firmware and **reboots once by itself** | ok (`f99cd50`, 2026-11-29): boot messages, terminal, one reboot by itself, no manual step |
| 2 | Kernel + slot | `P uname -a; cat /proc/cmdline` | `6.18-sdm845`, `mobile.root=UUID=…` | ok: 6.18.61-1 (`81574fb`, 2026-11-30) |
| 3 | Root fs grown to userdata | `P df -h /; findmnt /` | ~100+ GB, not 4 GB | ok: 109 GB, `/dev/sda17` |
| 4 | Failed units | `P systemctl --failed` | empty, or note each | ok (`f99cd50` first boot): none |
| 5 | USB networking | section 0 | SSH works | ok on the `1008c2d` image: no manual step, `cdc_ether`, ping + SSH |
| 6 | Firmware from Android | `P journalctl -b -1 -u droid-juicer; cat /var/lib/droid-juicer/status.json; ls /lib/firmware/updates/qcom/sdm845/oneplus6/` | adsp/cdsp/modem/venus/wlanmdsp … (`-b -1`: it ran in the boot before its reboot) | ok (`f99cd50`): extracted on the first boot by itself (udev wait) |
| 7 | Remote procs (DSPs) | `P grep . /sys/class/remoteproc/*/{name,state}` | adsp, cdsp, modem `running` | ok: adsp, slpi, modem running; cdsp offline as on Mobian |
| 8 | Display: output | `P phonectl display list --json` | `DSI-1` connected, 1080×2280 (else fix `internal_output` in `/etc/lpl/device.conf`) | ok: `DSI-1` 1080×2280, scale 2.5 |
| 9 | Display: GPU | `P journalctl -b \| grep -iE 'msm\|a630\|zap'`; `P head ~/.cache/sway.log` | msm DRM + Adreno 630 loaded, no pixman fallback | ok: msm bound the Adreno 630, `a630_sqe` / `a630_gmu` loaded, no pixman; some `Page-flip failed … busy` |
| 10 | Screenshot | `H ssh phone@10.66.0.1 phonectl screenshot - > shot.png` | tmux terminal + nav bar at scale 2.5 | ok |
| 10a | Remote screen | `P phonectl vnc on; phonectl vnc status --json`, then section 0 (VNC) | `listening: ["127.0.0.1"]`, viewer shows the screen; `phonectl vnc off` | ok: localhost only, RFB through the SSH tunnel (Wi-Fi), refused on the network; no viewer opened |
| 11 | Touch: device | `P grep -A4 -i touch /proc/bus/input/devices` | a touchscreen `eventN` (name → lisgd config) | ok: `Synaptics S3706B` |
| 12 | Touch: events | `P sudo timeout 5 cat /dev/input/eventN \| od -An -tx1 \| head` while tapping | bytes appear | ok: taps work (owner) |
| 13 | Touch: sway | `P SWAYSOCK=$(ls /run/user/$(id -u)/sway-ipc.*.sock) swaymsg -t get_inputs \| grep -B2 -A6 touch` | type `touch`, mapped to DSI-1 | ok: type `touch`; taps land centred (owner) |
| 14 | Wi-Fi: interface | `P ip -br link; dmesg \| grep -i ath10k` | `wlan0`, ath10k firmware loaded | ok: `wlan0`, ath10k_snoc firmware loaded |
| 15 | Wi-Fi: iwd | `P systemctl is-active iwd; systemctl is-enabled NetworkManager; phonectl wifi status --json` | `active`, `masked` (images from session 45 on: no NetworkManager, "not-found"); `available: true`, device `wlan0` | ok |
| 15a | Wi-Fi: scan | `P phonectl wifi list --scan` (or `iwctl station wlan0 scan; iwctl station wlan0 get-networks`) | your networks with signal | ok: `phonectl wifi list --scan` found 9 networks |
| 15b | Wi-Fi: connect | `P phonectl wifi connect SSID` (asks for the passphrase, saves `/var/lib/iwd/<name>.psk`; or `iwctl station wlan0 connect SSID`) | `wlan0: connected to SSID  192.168.…` | ok (owner, on the phone) |
| 15c | Wi-Fi: internet | `P ip route; resolvectl status wlan0; ping -c3 debian.org` | default route via wlan0, DNS from DHCP | ok: route, DNS, names resolve (`ping` not installed) |
| 16 | Battery | `P grep -E 'STATUS\|CAPACITY\|VOLTAGE_NOW' /sys/class/power_supply/*/uevent` | sane %, `Charging` on USB | ok: unplugged, charger `Discharging`, 115–233 mA with the screen on. The gauge kept `Full` down to 99 %, then `Discharging` at 98 % and 97 % (recheck 17:27). Screen off, awake: about 50 mA (34 mAh in 42 min). Its `charge_now` is above `charge_full` |
| 17 | Audio: card | `P cat /proc/asound/cards` | sdm845 card | ok: `sdm845 - OnePlus 6` |
| 18 | Audio: UCM | `P alsaucm listcards; alsaucm -c <card> list _verbs` | the sdm845 card; verbs `HiFi`, `VoiceCall` (Mobian's profile, see note) | ok: `HiFi`, `Voice Call` |
| 18a | Audio: play | `P alsaucm -c <card> set _verb HiFi; speaker-test -c2 -t wav -l1` | sound from the speaker | ok: heard on the speaker (owner), `Speaker Volume` 2 of 6, `plughw:O6,2` |
| 19 | Suspend | `P cat /sys/power/mem_sleep; sudo systemctl suspend` → wake with Power → `P journalctl -b \| grep -iE 'suspend\|resume'` | wakes; SSH back after re-plug | ok: `s2idle`, asleep 2.5 min, woke by Power; screen, Wi-Fi (about 1 s), SSH, DSPs, sound card, Bluetooth back; USB unplugged. Power use not measured |
| 20 | Nav bar | tap ◀ ☰ ⌂ ⌨ ⊕ ▶ | each reacts (as in the VM) | ok (owner); new bars of ADR 0017 copied onto the phone 2026-11-28: layout, press flash, ◀ ▶ ⌂ ☰ from the browser (owner) |
| 21 | On-screen keyboard | tap ⌨, type in the terminal | wvkbd shows, keys type | ok: shown, commands typed on the phone |
| 22 | Lock | `P phonectl lock` → PIN 1234 on the pad | unlocks; wrong PIN delays | ok: wrong PIN refused, `1234` unlocks (owner + journal) |
| 23 | Lock on start | `P sudo sed -i 's/^lock_on_start=.*/lock_on_start=yes/' /etc/lpl/device.conf && sudo reboot` | PIN pad first, bar after unlock (ADR 0014); set back to `no` if needed | ok (`1008c2d` image): PIN pad first, no terminal before it (owner), `1234` unlocks; Wi-Fi and USB SSH came back |
| 24 | Browser | tap ⊕, or `P phonectl browser open https://example.org` | Firefox overlay; `about:config` → `fission.autostart` = true | ok: ⊕ shows and hides it, on-screen keyboard types in it (owner); with ADR 0017: fills the space between the bars, preloaded, busy dot, ✕ returns to the terminal (owner, 2026-11-28). `about:config` not checked; Chinese text shows as boxes (no CJK font) |
| 25 | Browser RAM | `P ps -C firefox-esr -o pid,rss,cmd` | note RSS (ADR 0010 re-measure) | one page: 9 processes, 808 MiB summed RSS; system memory used 526 → 1069 MiB |
| 26 | Rotation / DPI | look at it | text size right at 2.5? | |
| 27 | Power button | short press, tap the dark screen, short press; long press (~5 s) | locks + screen off; no PIN dots; PIN pad; long press powers off (ADR 0018) | ok (owner, 2026-11-28, files copied onto the phone) |
| 28 | Lock before suspend | `P sudo systemctl suspend` → wake with Power | PIN pad, screen stays on | ok (owner, 2026-11-28) |
| 29 | Shell history | type a command, restart the phone, arrow up | the command is there (ADR 0019) | ok (owner, 2026-11-29): there after power off / on |
| 30 | SSH host key | `H ssh phone@10.66.0.1` before and after a restart | same key; new only after a reflash | ok: keys made on the first boot of `f99cd50`, same after its reboot; also kept after power off / on (earlier image) |
| 31 | Time zone | status bar; `P phonectl timezone` | your local time, set at build or with `phonectl timezone NAME` | ok: fresh `f99cd50` image has the build machine's zone |

Notes:
- **Clock** (no row; `1008c2d`, ADR 0016): wrong until the first network, then set by
  `systemd-timesyncd` about 40 s after Wi-Fi connected (+7 months); correct straight after
  the next restart. Default time zone is UTC (`timedatectl set-timezone …` by hand).
- **Journal (#6):** Mobian's `mobian-tweaks-common` kept one week
  (`MaxRetentionSec=1week`; not installed since the trim, session 45). When the wrong clock (April) was set to November, the logs of
  the first boots were removed. With time sync this can happen at a first sync.
- **Battery, idle** (2026-11-28/29): screen off, awake, Wi-Fi: 100 → 85 % in 9 h 49 min,
  about 485 mAh = 49 mA.
- **Display driver** (2026-11-29): the start-up screen off/on once left every frame
  failing until a restart (removed; ADR 0018). If the phone feels slow:
  `P sudo dmesg | grep -c "ctl start interrupt wait failed"` (should be 0).
- **Start-up** (2026-11-29, power off / on, with the screen off/on since removed): boot messages, dark, keypad for about a
  second, dark (the `screen_cycle_on_start` blink), keypad lit. Waking the screen
  sometimes shows a pink, slightly shifted keypad for half a second.
- **Status bar** (no row; ADR 0017): clock left of the camera, Wi-Fi and battery right of
  it; height 32 and inset 14 fit (owner, 2026-11-28).
- **Unplugged** (2026-11-28): the USB controller still reported `configured` and `usb0`
  kept its address. Harmless so far (a replug worked before).
- **Bluetooth** (no row): controller powered, a scan found 8 devices (2026-11-28); not
  paired.
- **Wi-Fi (#14–15c):** iwd alone, with its own DHCP (`EnableNetworkConfiguration=true`
  in `/etc/iwd/main.conf`, same in the VM) and DNS via systemd-resolved; NetworkManager
  was installed (from `sdm845-support`) but masked; not installed since the trim (ADR
  0013, session 45). `phonectl wifi connect
  SSID` asks for the passphrase (or reads stdin's first line: `echo PASS | phonectl wifi
  connect SSID`) and writes it via `sudo` into iwd's own file `/var/lib/iwd/<name>.psk`
  (root, 0600) — never on a command line. `<name>` is the SSID if it has only ASCII
  letters, digits, space, `-`, `_`; otherwise `=` + hex (iwd.network(5)). A wrong
  passphrase leaves no file; a saved one that's wrong: `iwctl known-networks SSID
  forget`. Tested in the VM by `make test` with `mac80211_hwsim` (tests/wifi-hwsim.sh:
  scan, wrong/right passphrase, DHCP lease); not on the phone.
- **Audio (#17–18a):** Mobian's `alsa-ucm-conf` (pinned at 600, the one ADR 0013
  exception: only it has the OnePlus 6 profile) and Debian's `alsa-utils` are in the
  image (session 13). No PipeWire/PulseAudio yet: plain ALSA. Mobian's wiki also says to
  `systemctl mask alsa-restore` and delete `/var/lib/alsa/asound.state` if audio
  doesn't work (not done in the image; try it here and note the result).
- **Suspend (#19):** Mobian lists suspend as partly broken on this phone (power drain,
  no wake on calls). 2026-11-28: the SoC's deep-sleep counters (`qcom_stats` `aosd`,
  `cxsd`) stayed 0, so it may save little power. Since ADR 0018 the phone locks before
  every suspend and a short press of Power locks and switches the screen off.

## 2. Record for the trim step (ADR 0013 phase-1 plan, step 2)

Saved 2026-11-28 in `~/lpl-firstboot/` on the dev host (outside git), over Wi-Fi SSH.

Save everything into one folder on the host (not in git if it shows serials/MACs;
summarise in STATUS.md / the device README):

```sh
H$ mkdir -p ~/lpl-firstboot && cd ~/lpl-firstboot
H$ S='ssh phone@10.66.0.1'
H$ $S 'systemctl list-units --type=service --state=running --no-pager' > services-running.txt
H$ $S 'systemctl list-unit-files --state=enabled --no-pager'          > units-enabled.txt
H$ $S 'systemctl --failed --no-pager'                                > units-failed.txt
H$ $S 'lsmod'                                                         > lsmod.txt
H$ $S 'sudo dmesg'                                                    > dmesg.txt
H$ $S 'sudo dmesg | grep -iE "firmware|direct-loading|failed to load"' > firmware.txt
H$ $S 'journalctl -b --no-pager'                                      > journal.txt
H$ $S 'ls -lR /lib/firmware/updates 2>/dev/null'                      > firmware-juiced.txt
H$ $S 'grep . /sys/class/remoteproc/*/{name,state,firmware}'          > remoteproc.txt
H$ $S 'dpkg-query -W -f "\${Package}\t\${Version}\n"'                  > packages.txt
```

Then, for each of these, stop it and see what breaks (Wi-Fi #14, audio #17, battery #16).
**Done (session 45, ADR 0013 phase 1), read-only:** what runs and loads was recorded on
the phone (2026-12-05) instead of stopping units; the image now has an explicit package
list. Reasons and the record: [notes/oneplus6-package-list.md](notes/oneplus6-package-list.md).

| Unit / package | From | Role | Trim (session 45) |
|---|---|---|---|
| `rmtfs.service` (`rmtfs`) | Debian | modem EFS for the modem DSP — Wi-Fi firmware runs there | kept (running) |
| `tqftpserv.service` (`tqftpserv`) | Debian | TFTP over QRTR for DSP firmware/config | kept (running) |
| `pd-mapper.service` (`protection-domain-mapper`) | Debian | protection domains for adsp/cdsp/modem | kept (running) |
| `qrtr-ns` / `qrtr-tools` | Debian | QRTR name service; `qrtr-lookup` for `lpl-adsp-link` | kept (running) |
| `droid-juicer.service` | Debian | copies firmware from Android partitions (first boot) | kept |
| `q6voiced.service` (`qcom-phone-utils`) | Debian | call audio | kept with its package (running; unsure) |
| `qcom-modem-setup.service` (`qcom-phone-utils`) | Debian | modem (ADR 0023) | kept |
| `bootmac-bluetooth.service`, udev `bootmac` rules (`qcom-phone-utils`) | Debian | stable Wi-Fi/BT MAC addresses | kept |
| `qbootctl.service` (`qbootctl`) | Debian | marks the A/B slot good | kept |
| `ModemManager` + `polkitd` | Debian | mobile data, SMS (ADR 0023) | kept (`rootfs.yaml`); Mobian's quick suspend/resume now our drop-in |
| `NetworkManager.service` (`mobile-usb-networking` dep) | Debian | was masked since session 13 | **removed** |
| `iwd.service` (`iwd`, `wireless-regdb`) | Debian | Wi-Fi + its DHCP | kept (`rootfs.yaml`) |
| `alsa-ucm-conf` | **Mobian** (pinned, ADR 0013 exception) | OnePlus 6 audio profile | kept |
| `mobile-usb-gadget` / `mobile-usb-network-setup` | Mobian | were masked; we use `lpl-usb-gadget` | **removed** |
| `systemd-zram-generator` (zram swap) | Debian | swap in RAM | kept (unsure) |
| `make-dynpart-mappings` | Debian | Android dynamic partitions: the OP6 has none | **removed** (with `dmsetup`) |
| `libqmi-utils` | Debian | QMI tools (`qcom-modem-setup`) | kept |
| `firmware-qcom-soc`, `firmware-atheros` | Debian non-free-firmware | GPU microcode, ath10k WCN3990 | kept (loaded every boot) |
| `mobian-tweaks-common` (+ `mobile-tweaks-common`) | Mobian (+ Debian) | journald retention, PAM numeric passwords, logind, ModemManager quick resume | **removed**; quick resume moved into our overlay |
| `libdrm-freedreno1` | Debian | not used by Mesa 25 | **removed** |

Also record:
- the sway output name and mode (`phonectl display list --json`) and the touch device
  name — for `device.conf` and the lisgd config;
- which firmware files were requested and from where (`firmware.txt`): `/lib/firmware`
  (Debian packages) vs `/lib/firmware/updates` (droid-juicer);
- the partition list (`ls -l /dev/disk/by-partlabel/`), to confirm the flashing runbook.
