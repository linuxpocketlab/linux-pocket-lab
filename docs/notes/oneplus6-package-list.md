# OnePlus 6: the explicit device package list (ADR 0013 phase 1, session 45)

Until session 45 the OnePlus 6 recipe installed Mobian's metapackage
`qcom-support-common` (what `sdm845-support` pulls in, without its 6.12 kernel) and
everything it depends on. Now the recipe names each package with a reason
(`image/devices/oneplus-enchilada/oneplus-enchilada.yaml`). This note says what the
phone actually ran and loaded, what stays, what went, and why.

## What the phone uses (recorded 2026-12-05, read-only)

Phone: `227fcf5` first-boot image (flashed 2026-12-01) plus later syncs, kernel
6.18.61-1, up 5.5 h, `running`, no failed units. Over Wi-Fi (`HostKeyAlias=10.66.0.1`),
nothing changed on the phone. Raw record (private: serial numbers, MACs):
`out/phone-notes/trim-20261205/` on the dev laptop (`dpkg -l`, `apt-mark showmanual`,
`apt-cache depends --recurse` for `qcom-support-common`, units, `lsmod`, dmesg and five
boots' kernel journals for firmware, `/lib/firmware`, initramfs and kernel hooks, the
initrd itself).

- **Packages:** 492; 131 marked manual (the image's apt steps).
- **Running services** (21): bluetooth, dbus, getty tty1 + serial ttyMSM0, iwd,
  ModemManager, pd-mapper, polkit, **q6voiced**, qrtr-ns, rmtfs, ssh, journald, logind,
  networkd, resolved, timesyncd, udevd, tqftpserv, user@0, user@1000. Oneshots that ran:
  `bootmac-bluetooth`, `qbootctl` (marks the slot good), `qcom-modem-setup`,
  `lpl-adsp-link`, `lpl-modem-enable`, `lpl-usb-gadget`, `systemd-zram-setup@zram0`,
  `nftables`. Masked: NetworkManager (3 units), `mobile-usb-gadget`,
  `mobile-usb-network-setup`.
- **Firmware loaded** (kernel log): from droid-juicer's `/lib/firmware/updates/`: adsp,
  cdsp (fails to start: "segment outside memory range", as in earlier boots), slpi, mba +
  modem, `qca/crbtfw21.tlv` + `qca/oneplus6/crnv21.bin` (Bluetooth); from Debian packages:
  `qcom/a630_sqe.fw`, `qcom/a630_gmu.bin` (`firmware-qcom-soc`), ath10k WCN3990
  `board-2.bin` / `firmware-5.bin` (`firmware-atheros`). `a630_sqe.fw` is asked for once
  from the initrd too and only found after the root filesystem (as before).
- **Swap:** `/dev/zram0`, 3.7 GiB, lz4 (systemd-zram-generator).
- **Initramfs hooks:** `lpl-display` (ours), `qcom-firmware` (qcom-phone-utils),
  `dmsetup`, `fsck`, `keymap`, `klibc-utils`, `kmod`, `resume`, `thermal`, `udev`,
  `zz-busybox`; scripts `mobile-root` (init-premount, local-bottom, qcom-phone-utils).
  **Kernel postinst hooks:** `initramfs-tools`, `zy-lpl-dtb` (ours), `zz-qcom-bootimg`
  (qcom-phone-utils).
- **What only Mobian's tweak packages set, and was in effect:** ModemManager ran with
  `--test-quick-suspend-resume` (Debian's `mobile-tweaks-common`); journald kept one
  week (`MaxRetentionSec=1week`, `mobian-tweaks-common`); PAM's `pam-mobian` let users
  set 4-digit passwords themselves (`minlen=4`, no `obscure`); logind's power key
  settings (ours set the same, ADR 0018).
- **No `super` partition** (Android dynamic partitions): the partition list has
  `system_a/b`, `vendor_a/b` etc. directly; no process maps `libdrm_freedreno.so.1`, and
  Mesa 25's `libgallium` doesn't refer to it.

## The list

From `rootfs.yaml` (every image, unchanged): `modemmanager` + `polkitd` (ADR 0023),
`nftables` (ADR 0024), `iwd` + `wireless-regdb`, `initramfs-tools`, `python3` (our kernel
hook). Device recipe, `recommends: false`:

| Package | Why |
|---|---|
| `busybox` | initramfs shell and tools (Mobian's initrd has it; a Recommends we skip) |
| `linux-image-6.18-sdm845` | kernel + DTB, pinned (ADR 0013); not `sdm845-support`, which wants 6.12 |
| `qcom-phone-utils` | `mobile-root` initramfs scripts (root from `mobile.root`), `qcom-firmware` initramfs hook, `zz-qcom-bootimg` kernel hook, `qcom-modem-setup`, `bootmac` (Wi-Fi / Bluetooth MAC), `q6voiced` |
| `mkbootimg` | boot image: `bootimg.sh` at build time, `zz-qcom-bootimg` on the phone |
| `qbootctl` | A/B slots: `qbootctl.service` marks the booted slot good; `zz-qcom-bootimg` writes the active slot |
| `droid-juicer` | first boot: device-signed firmware from the Android partitions |
| `firmware-qcom-soc` | GPU microcode `a630_sqe.fw`, `a630_gmu.bin`, loaded every boot |
| `firmware-atheros` | Wi-Fi: ath10k WCN3990 `board-2.bin`, `firmware-5.bin`; Bluetooth fallback |
| `rmtfs` | the modem DSP's file system; Wi-Fi runs on that DSP |
| `tqftpserv` | firmware / config files to the DSPs over QRTR |
| `protection-domain-mapper` | protection domains for the DSPs (audio, modem) |
| `qrtr-tools` | QRTR name service; `qrtr-lookup` for `lpl-adsp-link` (sound card workaround) |
| `libqmi-utils` | `qmicli` for `qcom-modem-setup`; ModemManager's Recommends (ADR 0023) |
| `bluez` | `bluetoothd` (`bootmac-bluetooth` sets the address through it); a dependency of `qcom-phone-utils` anyway |
| `systemd-zram-generator` | zram swap (half the RAM, at most 4 GiB), as Mobian |

Audio, a separate step: `alsa-ucm-conf` (Mobian's, pinned at 600: the OnePlus 6
profile, ADR 0013) and `alsa-utils`.

Ours instead of a package: `/etc/systemd/system/ModemManager.service.d/lpl-quick-resume.conf`
(the `--test-quick-suspend-resume` the phone ran with).

### Unsure, kept

- **`systemd-zram-generator`:** zram swap was set up but held 4 KiB at the time of the
  record; whether Firefox ever needs it on 8 GB isn't known. Kept as Mobian has it.
- **`q6voiced`** (in `qcom-phone-utils`, running): call audio; we have no calls. It comes
  with the package; not disabled (no unit changes in this trim).

## Dropped

| Package | Was | Why it can go |
|---|---|---|
| `qcom-support-common` | Mobian metapackage | holds no files; replaced by the list |
| `mobian-tweaks-common` | Mobian | journald 1 week (dropped: the journal now keeps what journald's size limits allow, so a clock jump at the first time sync no longer deletes the first boots' logs), PAM `pam-mobian` (PINs are set by root: `first-start.py` with `chpasswd`, the runbook with `passwd phone` as root; with Debian's default, as in the VM, root's `passwd` takes 4 digits and a user's own `passwd` refuses them: checked in the VM), `u-boot-menu` config (no U-Boot here) |
| `mobile-tweaks-common` | Debian, via the above | ModemManager quick resume (moved into our overlay, above), logind power key (ours, ADR 0018), Qt / Mozilla Wayland variables (Firefox is Wayland-native; Xwayland is off), an NM udev rule, GNOME schema override, a wallpaper |
| `mobile-usb-networking` | Mobian | NetworkManager USB gadget, masked since bring-up: `lpl-usb-gadget` + networkd |
| `network-manager` (+ `libnm0`, `libteamdctl0`, `libndp0`, `libnewt0.52`, `libbluetooth3`, …) | Debian | masked since session 13: iwd + systemd-networkd (ADR 0004) |
| `make-dynpart-mappings` (+ `libdevmapper1.02.1`, `dmsetup`) | Debian | maps Android dynamic (`super`) partitions; the OnePlus 6 has none. Takes `dmsetup`'s initramfs hook with it: no device-mapper in our boot (root is a plain ext4 on `userdata`) |
| `libdrm-freedreno1` | Debian | nothing installed depends on it, no process maps it, Mesa doesn't refer to it |
| `libglib2.0-bin` | Debian | only `mobian-tweaks-common` wanted it; we use `busctl` |

Overlay files that only served the dropped packages are gone too:
`/etc/NetworkManager/conf.d/50-lpl-usb0.conf`, the empty
`/etc/udev/rules.d/90-nm-gadget-managed.rules`; `setup-wifi.sh` now fails the build if
NetworkManager, wpasupplicant or connman get in, instead of masking NetworkManager.

## Before / after (built images)

Built 2026-12-05 (`make image-oneplus6`, the same day, same Debian mirror state) from
`main` before the trim and with it. **Both with a local, uncommitted kernel pin to
6.18.65-1**: Mobian had removed our pinned 6.18.61-1 that day (ADR 0013 note), so neither
side builds with the committed pin. The kernel is the same on both sides, so the
comparison holds; `check-oneplus6` (with the same override) passed on both, and on the
trimmed release image.

| | Before | After |
|---|---|---|
| Packages | 404 | **388** (−16) |
| From Mobian | 5 | **2** (kernel, `alsa-ucm-conf`) |
| Root filesystem used | 1835 MiB, 32 276 inodes | **1812 MiB** (−23), 31 789 inodes |
| `rootfs.img` on disk | 1788 MiB | 1756 MiB |
| Firmware files (`/usr/lib/firmware`) | 479 | 479, **identical** |
| Initramfs entries | 1255 (ramdisk 20.0 MiB) | 1246 (19.6 MiB) |

- **Packages gone:** `dmsetup`, `libbluetooth3`, `libdevmapper1.02.1`,
  `libdrm-freedreno1`, `libglib2.0-bin`, `libglib2.0-data`, `libndp0`, `libnewt0.52`,
  `libnm0`, `libteamdctl0`, `make-dynpart-mappings`, `mobian-tweaks-common`,
  `mobile-tweaks-common`, `mobile-usb-networking`, `network-manager`,
  `qcom-support-common`. None added.
- **Units:** gone are NetworkManager's three units and Mobian's two USB networking units
  (each enabled *and* masked before, so none of them ran), `nm-dispatcher`'s alias,
  `make-dynpart-mappings@.service` (template, never instantiated). New:
  `ModemManager.service.d/lpl-quick-resume.conf` (replaces `mobile-tweaks.conf`, same
  `ExecStart`) and, in dev images, `lpl-netconsole.service` (started by udev, not
  enabled). Everything else in `/etc/systemd/system` is the same.
- **Initramfs, gone (9 entries):** `usr/sbin/dmsetup`, `libdevmapper.so.1.02.1`,
  `libudev.so.1` (only `libdevmapper` needed it: no file left in the trimmed initrd links
  `libudev`, and every library any of its binaries needs is there), `dm-mod.ko`, and the
  udev rules `55-dm`, `60-persistent-storage-dm`, `95-dm-notify`. Why: they came with
  `dmsetup`'s initramfs hook; our root is a plain ext4 on `userdata`, no device mapper.
  The `mobile-root` scripts, `qcom-firmware` hook, `lpl-display` and `busybox` are there
  as before.
- **udev rules gone:** NetworkManager's four (`84-nm-drivers`, `85-nm-unmanaged`,
  `90-nm-gadget-managed`, `90-nm-thunderbolt`), the three device-mapper rules, our empty
  override of `90-nm-gadget-managed`.
- **Kernel postinst hooks:** unchanged (`initramfs-tools`, `zy-lpl-dtb`,
  `zz-qcom-bootimg`).

Raw lists: `out/phone-notes/trim-20261205/build-before/`, `build-after/` (dev laptop).
