# 0013 — Mobian repo for device packages

- Status: accepted (owner, 2026-11-24); kernel moved to 6.18 (owner, 2026-11-30); our
  copy of each pinned package, kernel 6.18.65-1 (owner, 2026-12-05)
- Date: 2026-11-24

**Context:** The OnePlus 6 (and other SDM845 phones) need a mainline-based kernel with
device trees, firmware and a few Qualcomm helper services that Debian itself doesn't
ship (or not all of them). Mobian maintains them in its own apt repo
(`https://repo.mobian.org/`): the metapackage `sdm845-support` pulls in
`linux-image-6.12-sdm845` and `qcom-support-common` (since 2026-11-30 we install
`qcom-support-common` and a 6.18 kernel without it, below) (session 9 research, see
`image/devices/oneplus-enchilada/README.md`). Building our own kernel is out of scope
(ADR 0001: Debian-based, reuse Mobian's work).

**Decision:**
- **Only in device images.** The Mobian repo is added by device recipes
  (`image/devices/<codename>/`), never by `rootfs.yaml`, the dev VM or the arm64 QEMU image.
- **Keyring:** Debian's `mobian-archive-keyring` package (installed from Debian, then the
  repo is added with `Signed-By:` pointing at its keyring).
- **Apt pinning — Debian preferred:** every Mobian package gets priority -1 (never
  installed), except an explicit allow-list of device packages pinned low (100): it
  installs when only Mobian has the package, but Debian's version wins when both have
  it, and nothing from Mobian upgrades a Debian package. Allow-list: `sdm845-support`
  (now `qcom-support-common`, see the kernel below), its kernel (`linux-image-*-sdm845`), the device firmware and the Qualcomm helper
  services. Sketch (`/etc/apt/preferences.d/lpl-mobian`):

  ```
  Package: *
  Pin: release o=Mobian
  Pin-Priority: -1

  Package: sdm845-support qcom-support-common linux-image-*-sdm845 <firmware…> <helpers…>
  Pin: release o=Mobian
  Pin-Priority: 100
  ```
- **Suite: Mobian `trixie`** (owner, session 12) — matches our Debian stable base
  (`rootfs.yaml` debootstraps trixie). Not `forky` (Mobian's testing-based suite).
  `trixie-updates` too (builder session 12, **kept by the owner** session 13): Mobian's
  update pocket for trixie (same key, `o=Mobian`, so the same pins apply): `trixie` has
  `linux-image-6.12-sdm845` 6.12.90, `trixie-updates` 6.12.117 (2026-11-24). Component
  `main` only (Mobian's `non-free-firmware` holds nothing for SDM845); Debian's
  `non-free-firmware` is enabled in device images for `firmware-qcom-soc` and
  `firmware-atheros`.
- **Kernel: `linux-image-6.18-sdm845` pinned to 6.18.61-1 (owner, 2026-11-30).** From
  Mobian's `trixie-updates`, by a version pin (`Pin: version 6.18.61-1`, priority 100);
  every other version gets -1, at build time and on the phone. This drops the 6.12.90-1
  pin of 2026-11-28 (history below).
  - **Why:** the newer 6.12 (6.12.117-1) had constant UFS storage errors on this phone, so
    staying on 6.12 meant staying on 6.12.90 without kernel fixes. 6.18.61-1 is clean: no
    UFS, I/O or ext4 errors in the soak (3 boots, about 1 day; counted in each boot's
    kernel log on 2026-11-30), and standby drain similar to 6.12 (1.73 %/h in a night with
    a restart in it, against 1.53 %/h).
  - **Not metapackage:** `sdm845-support` depends on the 6.12 kernel package and holds no
    files, so the recipe installs the kernel and `qcom-support-common` itself. This
    replaces "`sdm845-support` as-is" in the phase-1 plan below; the rest of it stands.
  - **Needed for the first boot:** FAT is a module in 6.18 and `droid-juicer` only tries
    filesystems the kernel already lists: a drop-in loads `vfat` before it. UFS and ext4
    are modules too: `make check-oneplus6` requires them in the initrd (or built in).
  - **Not tested** when decided: suspend, a run of more than about a day, a first boot
    with the `vfat` drop-in (done by hand on the first 6.18 flash).
  - **First flash from `main` (2026-11-30):** the first boot worked by itself (`vfat`
    drop-in), no storage errors. **Found: the sound card is sometimes missing** (2 of 5
    6.18 boots with firmware, one of them before this flash; the saved 6.12 logs checked
    all show the audio devices). Open bug (TASKS), runbook "Real-phone log".
  - **Workaround for it (owner, 2026-11-30): a conditional self-heal**, for the failure
    "ADSP up, no services" (about 1 in 10 boots: 3 of 29). `lpl-adsp-link.service`
    (`/usr/share/lpl/adsp-link.sh`), **enabled by default in the OnePlus 6 images**: if the
    audio DSP's service isn't listed about 20 s after it starts, it unbinds the DSP's QRTR
    channel, which is then opened again; otherwise it does nothing. **Cause unknown: it
    stays a workaround**, and the root cause stays open (TASKS). To see whether it acted,
    after a boot (as root): `journalctl -b -u lpl-adsp-link` — "reconnecting …" and
    "audio DSP back" lines if it did, only the start and end lines if not. Drop it when a
    kernel doesn't need it. Report for Mobian:
    `docs/notes/mobian-kernel-6.18.61-no-sound-card.md`.
  - **We patch the kernel package's DTB, one property (owner, 2026-12-04, session 43):
    `snps,usb2-gadget-lpm-disable`** on the USB controller (`usb@a600000`, dwc3), so it
    no longer offers USB 2 link power management (LPM, L1) to the host. Why: with a host
    that uses LPM (the dev laptop's xHCI) the idle link sleeps and wakes every few
    seconds, and 9 to 26 min after a plug it stayed in `Sleep` / `Early Suspend` without
    an interrupt; the laptop saw an empty port, a replug or `soft_connect` did nothing,
    only a dwc3 driver rebind or a restart helped. With LPM off at the laptop (usbcore
    quirk `1d6b:0104:k`) the link stayed up for the hour tested, never in
    L1 (TASKS, session 43). How:
    `/usr/share/lpl/dtb-quirks.py` (stdlib; adds the property in place, idempotent), run
    by our kernel hook `/etc/kernel/postinst.d/zy-lpl-dtb` at every kernel install,
    before Mobian's `zz-qcom-bootimg` packs the DTB into `boot.img` (the hook only warns
    on a failure, a failed hook would leave the boot image behind the modules), and by
    `bootimg.sh` (fails the build). `check-oneplus6` checks the property in `boot.img`
    and the hook's order. Costs: `dpkg --verify` lists the DTB as changed; a new DTB
    layout without that node makes the build fail (wanted) and an upgrade on the phone
    warn. Drop it when a kernel's DTB sets it, or when dwc3's L1 exit is fixed upstream.
- **Earlier: kernel pinned to 6.12.90-1 (owner, 2026-11-28 to 2026-11-30).**
  `linux-image-6.12-sdm845` from Mobian's `trixie` suite.
  - Why then: our first flashed image (6.12.117-1, 2026-11-27) died on the phone before
    systemd. Mobian's weekly `sdm845-phosh-20261122` booted there to Phosh with Wi-Fi and
    Bluetooth and ran 6.12.90-1 (`trixie` and `forky` list the same `.deb`, same file name
    and SHA-256 `0172c202…`, 2026-11-28).
  - That failure was likely a partial `userdata` flash (image size bug, runbook), not the
    kernel; whether 6.12.117 played a part is not shown.
  - **6.12.117-1 test (2026-11-28):** boots, but its UFS storage link errors from the
    first seconds on (first at about 5.7 s of kernel time): `ufshcd` UIC errors
    (`saved_err 0x4`, `uic 0x42`) every few seconds, each recovered by a reset (51 host
    resets in under 5 minutes). No I/O or filesystem errors seen. None in the saved logs
    of 6.12.90 or Mobian on this phone. Branch `test/kernel-6.12.117`; logs in
    `~/lpl-firstboot/kernel-117/` on the dev host.
  - **6.18.61-1 test (2026-11-29, branch `test/kernel-6.18.61`):** no UFS errors in a
    short run (about 17 min under read/write load, plus a second boot), then the soak
    above. Runbook "Real-phone log".
- **Debian sources (session 13):** every image (VM and device) lists Debian's
  `trixie`, `trixie-updates` and `trixie-security` (`rootfs.yaml`). They are
  `o=Debian`, so the Mobian pins don't touch them; "Debian wins" includes Debian's
  security fixes.
- **Services:** only what display, touch, Wi-Fi, audio and battery need. Modem-related
  services (ModemManager, QMI tools, call audio) wait for the data/SMS phase.

**Phase-1 plan (owner, session 11):**
1. **First boot on the phone: `sdm845-support` as-is**, like stock Mobian — a
   known-working baseline (kernel, firmware, Qualcomm helpers, also the modem pieces and
   NetworkManager it pulls in). This is a temporary exception to the services rule above,
   only for that first bring-up image; its pin allow-list holds every Mobian-only
   package `sdm845-support` pulls in (e.g. `droid-juicer`, `mobian-tweaks-common`,
   `mobile-usb-networking`), still with Debian preferred.
2. **Then trim:** record which services and firmware actually run and load (systemd
   units, `lsmod`, firmware requests in `dmesg`), switch the recipe to an explicit package
   list without the metapackages, and drop NetworkManager and the modem tools
   (`libqmi-utils`, `qcom-phone-utils`, ModemManager). Networking stays iwd +
   systemd-networkd (ADR 0004, as in the VM).
   **Wi-Fi already in the bring-up image (owner, session 13):** `iwd` +
   `wireless-regdb` from Debian; iwd handles Wi-Fi alone, with its own DHCP
   (`EnableNetworkConfiguration=true`) and DNS via systemd-resolved; NetworkManager
   (pulled in by `mobile-usb-networking`) is installed but **masked**
   (`setup-wifi.sh`; iwd + its config are in every image since session 14, `rootfs.yaml`).
   systemd-networkd only matches `en*` and `usb0`. So the trim only
   has to *remove* NetworkManager and `mobile-usb-networking`; nothing to switch over.
3. **Qualcomm helpers count as required hardware services** if Wi-Fi needs them:
   `rmtfs`, `tqftpserv`, `pd-mapper` (and `qrtr`, which they use) stay in the explicit
   list if Wi-Fi (or audio) doesn't work without them.

**Phase 1 done: explicit list (session 45, 2026-12-05).** What the phone runs and loads
was recorded read-only (units, modules, firmware, hooks; nothing stopped one by one), and
the recipe now installs an explicit list, each package with a reason:
[notes/oneplus6-package-list.md](../notes/oneplus6-package-list.md). No `sdm845-support`,
no `qcom-support-common`. **Dropped:** `mobian-tweaks-common`, `mobile-usb-networking`
(Mobian), NetworkManager, `mobile-tweaks-common`, `make-dynpart-mappings` (no dynamic
partitions on the OnePlus 6), `libdrm-freedreno1` (unused by Mesa 25). **Kept**, against
step 2's "drop the modem tools" (ADR 0023 came since): `modemmanager`, `polkitd`,
`qcom-phone-utils`, `libqmi-utils`, `rmtfs`, `tqftpserv`, `protection-domain-mapper`,
`qrtr-tools`, `nftables`; also `droid-juicer`, both firmware packages, `mkbootimg`,
`qbootctl`, `bluez`, `systemd-zram-generator` (unsure), `busybox`. **Taken over** from a
dropped package: ModemManager's `--test-quick-suspend-resume` (now our drop-in). **Let go
on purpose:** Mobian's journald one-week retention and its PAM rule for 4-digit
passwords set by the user (PINs are set by root). The pin allow-list is down to the kernel
and `alsa-ucm-conf` (2 Mobian packages). Not yet on the phone: it needs a flash.

**Consequences:**
- A third-party repo in device images: builds depend on repo.mobian.org being up and
  signed; the allow-list must be kept in step with Mobian's package names.
- If an allowed package depends on a Mobian-only *version* of a Debian package, apt
  fails at build time — visible, and handled by adding it to the allow-list on purpose.
- `sdm845-support` → `qcom-support-common` hard-depends on modem and phone pieces
  (`libqmi-utils`, `qcom-phone-utils`) and on NetworkManager (`mobile-usb-networking`):
  accepted for the first bring-up image only, removed by the trim (phase-1 plan).
- **A pinned version can vanish (builder's note, 2026-12-05, for the owner):** Mobian
  lists one build per kernel package in `trixie-updates`, and the replaced one may leave
  its pool too. On 2026-12-05 `6.18.61-1` was replaced by `6.18.65-1` (Release dated
  13:16 UTC) and is no longer in the pool (`6.18.32-1` and `6.18.65-1` are):
  since then no OnePlus 6 image builds from `main` ("no installation candidate"), here or
  in CI. No copy of the `.deb` was found (pool, laptop, the phone's apt cache); the phone
  still has the signed index naming its SHA-256 (`f5fb2da5…`). Choices: move the pin
  after a test flash (this ADR's rule), or keep our own copy of each pinned kernel
  `.deb`. STATUS, TASKS. **Owner's answer (2026-12-05): both**, below.
- **Our copy of every pinned package (owner, 2026-12-05, session 46).** For each pinned
  Mobian package (the kernel and `alsa-ucm-conf`) we keep the `.deb` and its source
  package (`.dsc` + tarballs; the kernel is GPL and its exact source must be on offer once
  images are published) outside git history: one **GitHub release of this repo per pin**
  (tag `pin-<source package>-<version>`, a pre-release, never "Latest"; files checked
  against Mobian's signed index before the upload). SHA-256 of each file in git:
  `image/devices/oneplus-enchilada/pinned-packages.txt`. The build takes a pinned
  package **from Mobian when Mobian's signed index has that version with our SHA-256,
  else from our copy** (fetched with `gh` by `build-image.sh`; CI checks the copies are
  there), **and fails if neither matches** (`install-pinned.sh`; record in the image at
  `/usr/share/lpl/pinned-packages.txt`). Builder's choices: a release over a CI cache
  (caches expire after 7 days unused, and a release is also the place to point a source
  offer at); `alsa-ucm-conf` is now pinned to **one version** (1.2.14-1mobian1, still at
  600) instead of "any of Mobian's", so the copy and the build can't drift apart. Costs:
  the releases live with the repo (they move with it when it goes public; a private repo
  needs `gh` logged in to build once Mobian drops a version); a new pin is a few manual
  steps (device README "Pinned packages").
  - **6.18.61-1 is not kept:** no copy was found anywhere (the phone's apt cache has only
    `curl` / `locales` from 12-01; the saved `227fcf5` images were built with `apt-get
    clean`; a `.deb` rebuilt from an installed system would not match `f5fb2da5…`), and
    Mobian's pool has dropped its source too (only 6.18.32-1 and 6.18.65-1). The flashed
    `227fcf5` images stay the only way back to it.
- **Kernel 6.18.65-1 (owner, 2026-12-05, session 46):** the pin moves to it, with this
  ADR's test flash right after (on-phone checks as for 6.18.61: TASKS, runbook). Result:
  runbook "Real-phone log": all checks passed; overnight soak (12.5 h, on battery, locked,
  data + Wi-Fi on) one suspend, no self-wake, ~31 mA (6.18.61: ~28 mA over an hour), no
  UFS / I/O / ext4 errors. **6.18.65-1 is the kernel now.**
- **Allow-list in practice (session 12, trixie; kernel 2026-11-30):** everything
  `qcom-support-common` needs is in Debian except `mobian-tweaks-common` and
  `mobile-usb-networking`; with those, `qcom-support-common` and
  `linux-image-6.18-sdm845` that is the bring-up allow-list
  (`image/devices/oneplus-enchilada/overlay/etc/apt/preferences.d/lpl-mobian`),
  plus `alsa-ucm-conf` (below): **5 packages** (6 with `sdm845-support`, before). The build (`check-mobian-origin.py`)
  fails if anything else comes from Mobian, or if an allow-list entry doesn't.
- **Exception: Mobian's `alsa-ucm-conf` (owner, session 13).** The OnePlus 6 audio
  profile (`ucm2/OnePlus/enchilada/`, `conf.d/sdm845/OnePlus 6.conf`) is only in
  Mobian's rebuild (1.2.14-1mobian1; Debian's 1.2.14-1 has none). Debian has the
  package too, so this one is pinned **above** Debian: `Pin-Priority: 600` (wins over
  Debian's 500, never downgrades). The only Mobian package that replaces a Debian one;
  `alsa-utils` (aplay, alsaucm) comes from Debian. Revisit when Debian's
  `alsa-ucm-conf` gets the profile (upstream alsa-ucm-conf), or ship the profile
  ourselves if Mobian's rebuild ever lags Debian.
- On SDM845 the Wi-Fi firmware runs on the modem DSP, so `rmtfs`, `tqftpserv`,
  `pd-mapper` and `qrtr` are probably needed for Wi-Fi (and the audio DSP) even without
  the modem phase — the trim step shows it.
