# OnePlus 6 (oneplus-enchilada) — device recipe

Status: **boots on the phone** since 2026-11-28
([runbook log](../../../docs/flashing-oneplus6.md#real-phone-log)). Since 2026-11-30 the
kernel is 6.18 (`linux-image-6.18-sdm845`, ADR 0013): **6.18.65-1** since 2026-12-05
(6.18.61-1 before, which Mobian dropped); before 6.18, 6.12.90-1.
First real device for phase 1 (SDM845, 1080×2280 AMOLED, 6/8 GB RAM, UFS, A/B slots,
fastboot).
Since session 45 an **explicit package list** (ADR 0013 phase 1 done): no Mobian
metapackage, no NetworkManager; each package with its reason in the recipe and in
[docs/notes/oneplus6-package-list.md](../../../docs/notes/oneplus6-package-list.md).
Before that it was the bring-up image: what Mobian's `sdm845-support` pulls in, with the
6.18 kernel in place of its 6.12.

```sh
make image-oneplus6-firstboot    # lock_on_start=no — flash this one first
make image-oneplus6              # lock_on_start=yes (ADR 0014)
make check-oneplus6              # boot.img header, DTB IDs, initrd drivers, rootfs contents
```

Artifacts in `out/oneplus6/` (`lpl-enchilada[-firstboot].*`): `boot.img` (Android boot
image), `rootfs.img` (bare ext4 for `userdata`), `packages.txt`. Flashing:
[docs/flashing-oneplus6.md](../../../docs/flashing-oneplus6.md); after the first boot:
[docs/first-boot-checklist.md](../../../docs/first-boot-checklist.md).

## Files

- `oneplus-enchilada.yaml` — debos recipe: `../../rootfs.yaml` with `kernel: ""`, then
  the Mobian repo, the kernel + the explicit device package list, Wi-Fi (iwd), audio
  (UCM + alsa-utils; PipeWire comes with the shared rootfs, ADR 0026), this overlay,
  `overlay-dev/` (dev images), the image, the boot image.
- `setup-mobian-apt.sh` — Mobian deb822 source (`trixie trixie-updates`, `main`, signed
  by Debian's `mobian-archive-keyring`) + Debian `non-free-firmware`.
- `overlay/etc/apt/preferences.d/lpl-mobian` — pins (ADR 0013): Mobian -1, the kernel at
  one version 100, `alsa-ucm-conf` at one version 600 (the one exception above Debian,
  session 13).
- `pinned-packages.txt`, `install-pinned.sh` — the two pinned packages, from Mobian or
  our copy ([Pinned packages](#pinned-packages-our-copies), below).
- `check-mobian-origin.py` — build fails if an installed package came from Mobian but
  isn't on the allow-list, or an allow-list entry didn't come from Mobian (2 expected:
  the kernel and `alsa-ucm-conf`).
- `setup-wifi.sh` — checks iwd is alone: fails if NetworkManager, wpasupplicant or connman
  get in (iwd, wireless-regdb and `/etc/iwd/main.conf` come from `rootfs.yaml` +
  `image/overlay`, shared with the VM since session 14).
- `overlay/etc/systemd/system/ModemManager.service.d/lpl-quick-resume.conf` — ModemManager's
  quick suspend/resume, as Mobian sets it (it came with `mobile-tweaks-common` until the trim).
- `overlay-dev/` — **dev images only** (all but `release=yes`): netconsole, the kernel log
  over the USB network to the laptop (`/usr/share/lpl/netconsole.sh on|off|status` as
  root, `netconsole=` in `device.conf`, off by default; laptop: `make netconsole`). Never in
  a release image (`release.sh`, `check-oneplus6`). Runbook:
  [flashing-oneplus6.md](../../../docs/flashing-oneplus6.md#netconsole-the-last-kernel-lines-before-a-crashdump-dev-images).
- `bootimg.sh` — mkbootimg in the chroot (adapted from Mobian's `bootloader.sh`).
- `overlay/usr/share/lpl/dtb-quirks.py` + `overlay/etc/kernel/postinst.d/zy-lpl-dtb` —
  USB 2 LPM off in the kernel package's DTB (`snps,usb2-gadget-lpm-disable`), at every
  kernel install before Mobian's `zz-qcom-bootimg`, and in `bootimg.sh`; else the USB
  network drops after minutes (ADR 0013 note, session 43).
- `overlay/usr/share/lpl/adsp-link.sh` + `lpl-adsp-link.service` — workaround: some 6.18
  boots have no sound card because the audio DSP's QRTR link is dead; re-connects it
  (needs `qrtr-lookup` from `qrtr-tools`; enabled by default, ADR 0013; cause unknown, TASKS).
- `overlay/etc/initramfs-tools/hooks/lpl-display` — puts the panel driver
  (`panel-samsung-sofef00`) in the initrd (session 17).
- `overlay/etc/lpl/device.conf` — `internal_output=DSI-1` (unverified name),
  `lock_on_start=yes` (the first-boot variant sets `no` at build time).
- `overlay/etc/firefox-esr/lpl-device.js` — site isolation ON (ADR 0010).
- Scale 2.5 and keyboard height 280: `scale=` / `keyboard_height=` in `device.conf`
  (until 2026-11-30 the scale was `lpl.scale=2.5` on the boot image's cmdline).

## How the image is put together (and where it follows Mobian)

Read 2026-11-24: mobian-recipes branch `mobian-trixie`, repo.mobian.org `trixie` /
`trixie-updates`, Debian trixie arm64 package lists, the package contents.

- **Repo + pins:** Mobian's own recipes pin Mobian *above* Debian (700); we do the
  opposite (ADR 0013). Since the trim only the kernel and `alsa-ucm-conf` come from
  Mobian. From Debian (the explicit list): `droid-juicer`, `firmware-qcom-soc` +
  `firmware-atheros` (non-free-firmware), `libqmi-utils`, `protection-domain-mapper`,
  `qcom-phone-utils`, `qrtr-tools`, `rmtfs`, `systemd-zram-generator`, `tqftpserv`,
  `mkbootimg`, `qbootctl`, `bluez`, `busybox`. Until the trim also `qcom-support-common`,
  `mobian-tweaks-common`, `mobile-usb-networking` (Mobian) and `libdrm-freedreno1`,
  `make-dynpart-mappings`, NetworkManager (Debian).
- Mobian's repo also has rebuilds of Debian packages (GTK 3, `alsa-ucm-conf`, `unl0kr`);
  the pins keep Debian's — except `alsa-ucm-conf` (owner, session 13): the OnePlus 6 UCM
  profile (`ucm2/OnePlus/enchilada/`) is only in Mobian's 1.2.14-1mobian1, so it is
  pinned at 600 and is the other Mobian package. `alsa-utils` from Debian.
- **Wi-Fi (session 13):** Debian's `iwd` + `wireless-regdb`; iwd alone with its own DHCP,
  DNS via systemd-resolved; NetworkManager (from `mobile-usb-networking`) was masked
  until the trim, not installed since (session 45).
  `phonectl wifi status|list|connect`.
- **Kernel:** `linux-image-6.18-sdm845` pinned to **6.18.65-1** from `trixie-updates`
  (6.18 since owner, 2026-11-30; 6.18.65-1 since 2026-12-05, ADR 0013), `uname -r` =
  `6.18-sdm845`. The DTB is in the package:
  `/usr/lib/linux-image-6.18-sdm845/qcom/sdm845-oneplus-enchilada.dtb`. `vmlinuz` is a
  gzip'd arm64 Image. Almost everything is a module, unlike 6.12-sdm845: UFS, ext4, vfat,
  dwc3, the USB gadget (`g_ether` too), QRTR, `msm` DRM and `ath10k_snoc`. So UFS and
  ext4 must be in the initrd, and `droid-juicer` needs `vfat` loaded first (drop-in
  `droid-juicer.service.d/`); `make check-oneplus6` checks both.
- **Boot image** (as Mobian's `bootloader.sh` + `configs/sdm845.toml`): header v0,
  page size 4096, offsets kernel 0x8000 / ramdisk 0x1000000 / second 0 / tags 0x100 on
  mkbootimg's default base 0x10000000 (Mobian passes no `--base`; pmOS uses base 0 —
  the bootloader seems not to care), kernel = vmlinuz + DTB concatenated, ramdisk = the
  initrd. Cmdline: `mobile.root=UUID=<rootfs> mobile.qcomsoc=qcom/sdm845
  mobile.vendor=oneplus mobile.model=enchilada console=ttyMSM0,115200 console=tty0
  init=/sbin/init ro loglevel=7`. Differences from Mobian: `console=tty0`
  last (boot messages on the screen), no `splash` (owner: fine, session 13; `lpl.scale`
  moved to `device.conf` in session 26).
  The kernel's `/dev/console` is the **last** `console=`: it gets the systemd status
  output and the initramfs prompt. If a serial console is ever used for debugging
  (UART pads), put `console=ttyMSM0,115200` **last** instead, or the emergency shell
  ends up on the screen without a keyboard.
  Why `mobile.*`: `qcom-phone-utils`' initramfs scripts take the root from `mobile.root`
  (Android bootloaders append their own `root=`), its initramfs hook adds the device
  firmware by `mobile.qcomsoc/model`, and its kernel hook `zz-qcom-bootimg` rebuilds the
  boot image on the phone from the flashed one (active slot via `qbootctl`).
- **Initrd (session 17):** initramfs-tools adds only the panels it finds on the build
  machine, so ours had none and the screen kept the logo until the root filesystem was
  mounted. Mobian gets them (all panels) from the newer initramfs-tools of `forky`
  (0.149+; corrected 2026-11-28, session 17 credited plymouth); we add the one we need
  with a hook. Also `busybox` from Debian (a Recommends of initramfs-tools that we skipped;
  Mobian's initrd has it). Still different from Mobian: no plymouth/`splash`, gzip
  instead of zstd.
- **Compared with Mobian's weekly image of 2026-11-22** (while we were on 6.12): header
  values identical, DTB byte-identical, kernel 6.12.90 there vs our 6.12.117 then; with
  the 6.12.90 pin the kernel was byte-identical too. Mobian's image is built on `forky`. Full list: runbook,
  "Differences to Mobian's image".
- **First boot:** `droid-juicer` copies the device-signed firmware (adsp, cdsp, modem,
  venus, wlanmdsp, a630_zap, BT nvm …) from the Android `vendor`/`modem`/`bluetooth`
  partitions into `/lib/firmware/updates/`, rebuilds the initrd and boot image, and
  **reboots**. systemd grows the 4 GB root filesystem to the size of userdata
  (`x-systemd.growfs`).
- **Layout:** Mobian's "bootonroot": one ext4 root filesystem with `/boot`, no ESP, made
  with `MKE2FS_DEVICE_SECTSIZE=4096` (UFS), cut out of the debos image so it has no
  partition table. Mobian converts it to an Android sparse image; we ship it raw (the
  debos container has no `img2simg`; fastboot sparses raw images itself — unverified).
- **USB networking:** see "SSH over USB" below.

## SSH over USB (first-boot way in)

`lpl-usb-gadget.service` (`/usr/share/lpl/usb-gadget.sh`) makes one CDC-ECM ethernet
gadget; systemd-networkd gives the phone's `usb0` **10.66.0.1/24** (Mobian's address)
and runs a DHCP server (host gets .2–.9, no route/DNS). SSH is keys-only with the key
injected at build time. Mobian's own `mobile-usb-gadget` / `mobile-usb-network-setup`
(NetworkManager) were masked on the bring-up image and are not installed since the trim. Host side:
[first-boot-checklist.md](../../../docs/first-boot-checklist.md) section 0.
The controller doesn't offer USB 2 LPM (DTB property, above): with it, the link stuck in
L1 after minutes and only a dwc3 driver rebind brought it back. If the laptop loses the
phone anyway (as root on the phone, over Wi-Fi):
`echo a600000.usb > /sys/bus/platform/drivers/dwc3/unbind; echo a600000.usb > /sys/bus/platform/drivers/dwc3/bind`.

## Pinned packages: our copies

Mobian lists one build per package and drops the old one from its pool (6.18.61-1 went on
2026-12-05, and with it every build of ours). So for each pinned package (the kernel,
`alsa-ucm-conf`) we keep the `.deb` **and its source package** (`.dsc` + tarballs: the
kernel's exact source, which we must be able to offer once images are published, GPL) as
assets of a GitHub release of this repo, tag `pin-<source package>-<version>` (a
pre-release, never "Latest"). `pinned-packages.txt` lists tag, SHA-256 and file name.

- **Build:** `build-image.sh` runs `scripts/fetch-pinned.sh out/oneplus6/pinned` (the
  `.deb`s, needs `gh` logged in; CI: `GH_TOKEN`; only warns). `install-pinned.sh` (chroot,
  after the device list) takes each from Mobian if Mobian's signed index has that version
  with our SHA-256, else our copy if its SHA-256 matches, else fails. It records the
  source in `/usr/share/lpl/pinned-packages.txt` (in the image; `check-mobian-origin.py`
  and `make check-oneplus6` read it) and leaves no copy behind.
- **Sources** (to hand on): `scripts/fetch-pinned.sh --all DIR`.
- **A new pin** (after a test flash): download the `.deb`, `.dsc` and tarballs from
  `https://repo.mobian.org/pool/main/…`, check them against Mobian's signed `InRelease` →
  `Packages` / `Sources` (`gpgv` with the keyring of `mobian-archive-keyring`), then
  `gh release create pin-<source>-<version> --prerelease --latest=false --target main FILES…`,
  add the four lines to `pinned-packages.txt`, change the version in `lpl-mobian`, and
  round-trip: `scripts/fetch-pinned.sh --all <empty dir>`. Keep the old pin's release (a
  way back, and its source for images already out).

## Decided (ADR 0013, owner 2026-11-24)

- The Mobian repo only in device images; keyring from Debian's `mobian-archive-keyring`.
- **Mobian suite: `trixie`** (owner, session 12) — matches our Debian stable base; plus
  `trixie-updates` (kept by the owner, session 13), component `main`.
- **Kernel pinned to one 6.18 build** from `trixie-updates` (owner, 2026-11-30;
  6.18.65-1 since 2026-12-05); moved only once a newer one is proven on the phone. We
  keep a copy of each pinned package and its source (below).
- **Debian sources:** `trixie`, `trixie-updates`, `trixie-security`, all with
  `non-free-firmware` here (session 13; `rootfs.yaml` + `setup-mobian-apt.sh`).
- Apt pinning: Debian preferred. Mobian packages -1, except an allow-list at 100.
- Services: only what display, touch, Wi-Fi, audio and battery need, and since
  [ADR 0023](../../../docs/adr/0023-mobile-data-sms.md) mobile data and SMS:
  `modemmanager` (Debian's, with `polkitd`) and `qcom-modem-setup`, whose exit 4 (no
  SIM) counts as success here. No call audio.

## Phase-1 plan (ADR 0013, owner, session 11)

1. **Bring-up image:** `sdm845-support`'s contents (like stock Mobian; since 2026-11-30
   without the metapackage, for the 6.18 kernel) — modem pieces and NetworkManager
   included. **Built (session 12), boots.**
2. **Record what runs** on the phone — done read-only 2026-12-05 (session 45):
   [notes/oneplus6-package-list.md](../../../docs/notes/oneplus6-package-list.md).
3. **Trim:** **done in the recipe (session 45)**, not yet on the phone (needs a flash):
   explicit package list without `sdm845-support` / `qcom-support-common`, no
   NetworkManager; networking = iwd + systemd-networkd (ADR 0004). Kept (ADR 0023):
   `modemmanager`, `polkitd`, `libqmi-utils`, `qcom-phone-utils` (also the `mobile.root`
   initramfs scripts, the firmware initramfs hook and the boot image kernel hook),
   `rmtfs`, `tqftpserv`, `protection-domain-mapper`, `qrtr-tools`.

## Still unknown (needs the phone)

1. SSH over USB: the kernel's built-in `g_ether` holds the USB controller, so our gadget
   fails (2026-11-28). The image itself boots; the 2026-11-27 failure was likely an
   incomplete `userdata` flash (runbook, "Real-phone log").
2. Names: the panel's sway output (`DSI-1`?), the touchscreen (for lisgd), Firefox pref
   load order (`lpl-device.js`).
3. Answered 2026-11-28: `fastboot boot` of a Linux image shows only the logo on this
   phone (Mobian's too); the raw userdata flash of 2026-11-27 left a readable ext4 of the
   right size (test A).
4. Wi-Fi: whether iwd works with ath10k_snoc (WCN3990) as well as wpasupplicant does
   for Mobian (iwd is tested in `make test` with `mac80211_hwsim` only).
5. Audio: whether Mobian's UCM profile works with plain ALSA (no PipeWire yet).
6. Which helpers Wi-Fi/audio need → kept all four (`rmtfs`, `tqftpserv`, `pd-mapper`,
   `qrtr`); not tested one by one (no phone changes in session 45).

## Sources read

- https://salsa.debian.org/Mobian-team/mobian-recipes (branch `mobian-trixie`) —
  `build.sh`, `rootfs.yaml`, `image.yaml`, `scripts/setup-apt.sh`,
  `scripts/setup-apt-nonfree.sh`, `include/partition-gpt.yaml`,
  `devices/qcom/{bootloader.sh,bootloader.yaml,extract-bootimg.sh,extract-parts.sh,packages-base.yaml,configs/sdm845.toml}`
- https://repo.mobian.org/dists/{trixie,trixie-updates}/ (Release, Packages, Contents)
- Debian trixie arm64 Packages / Contents; package contents of `mobian-archive-keyring`,
  `qcom-phone-utils`, `droid-juicer`, `rmtfs`, `mobile-usb-networking`,
  `mobile-tweaks-common`, `mobian-tweaks-common`, `linux-image-6.12-sdm845`,
  `alsa-ucm-conf` (Debian vs Mobian)
- https://wiki.debian.org/InstallingDebianOn/OnePlus/OnePlus6 (Mobian's install page)
- Mobian recipes are GPL-3.0; `bootimg.sh` is adapted, not copied (ADR 0011).
