# Flashing the OnePlus 6 (oneplus-enchilada) — runbook

Status: written before we had the phone (session 12). **Our image boots on the phone**
(since 2026-11-28; kernel 6.18.61-1 since 2026-11-30, **6.18.65-1** pinned since
2026-12-05, ADR 0013): terminal, touch,
Wi-Fi, SSH over Wi-Fi and USB. **Since 2026-12-06 the phone runs a release image from CI's
release assets** (ADR 0022); since 2026-12-07 the first public one, `cabebfa`. Next: [next phone step](#next-phone-step). Every step
that we couldn't check is marked **unverified**. Fix this file as you go: change "unverified"
into what actually happened.

Images: `make image-oneplus6-firstboot` (starts unlocked: use this one first) or
`make image-oneplus6` (starts at the PIN pad, ADR 0014), then `make check-oneplus6`.
Both land in `out/oneplus6/`:

| File | What | Goes to |
|---|---|---|
| `lpl-enchilada[-firstboot].boot.img` | Android boot image: kernel 6.18-sdm845 + enchilada DTB, initrd (with the panel driver), cmdline | `fastboot boot` (RAM), later `boot` partition |
| `lpl-enchilada[-firstboot].rootfs.img` | ext4 root filesystem, no partition table, 4 GB (grows to fill userdata on first boot) | `userdata` partition |
| `lpl-enchilada[-firstboot].packages.txt` | installed packages | (for the trim step, ADR 0013) |

Sources: Debian wiki *InstallingDebianOn/OnePlus/OnePlus6* (Mobian's install page, read
2026-11-24), Mobian's recipes (branch `mobian-trixie`), TWRP's and LineageOS' enchilada
device trees (partition names), linux-msm/rmtfs (`storage.c`). Mobian's commands are
for their images; ours have the same layout, so the same commands should apply.

> **Data loss.** Unlocking the bootloader wipes the phone. Flashing `userdata` replaces
> Android's data partition. Don't start with anything on the phone you want to keep.

> **Unique partitions.** Some partitions hold data that exists only on this phone (IMEI
> and radio calibration, sensor calibration, MAC addresses). No image anywhere can
> restore them. Step 3 backs them up **before anything Linux runs on the phone**.

## Real-phone log

**2026-11-27** (owner), first-boot image built that day (commit 932c6ce, green manual CI
run 46065840537; kernel 6.12.117):

| Step | Result |
|---|---|
| Unlock (step 2) | done |
| Backup (step 3) | full backup in `~/lpl-backups/`, verified: 110 ok |
| `fastboot boot` of our boot image (step 4) | "Booting OKAY", screen stayed on the logo |
| Flash `boot` + `userdata`, `dtbo` erased, reboot (step 5) | back to fastboot; slot a: `successful: no`, `retry-count: 5`; slot b (stock) fine |

Compared afterwards (session 17) with Mobian's weekly `sdm845-phosh-20261122`,
`boot-enchilada.img`:

| | Ours (2026-11-27) | Mobian |
|---|---|---|
| Header | v0, page 4096, kernel `0x10008000`, ramdisk `0x11000000`, second 0, tags `0x10000100` | identical |
| DTB | one, appended; `msm-id <0x141 0x20001>`, `board-id <8 0 0x459b 0x16>` | byte-identical |
| Kernel | 6.12.117-1 (`trixie-updates`, uploaded 2026-11-15, gcc 16), gzip 11.5 MB | 6.12.90-1 (gcc 15), gzip 11.4 MB; configs differ only by toolchain and newer upstream options |
| cmdline | `mobile.*`, `console=ttyMSM0,115200 console=tty0`, `loglevel=7 lpl.scale=2.5` | `mobile.*`, `console=ttyMSM0,115200`, `loglevel=7 splash` |
| initrd | 12.8 MB gzip, klibc only, **no panel driver** | 19.8 MB zstd, busybox, plymouth, all SDM845 panel drivers incl. `panel-samsung-sofef00` |

- **Found and fixed:** our initrd could not light the screen before the root filesystem
  was mounted. It now has the panel driver (initramfs hook `lpl-display`) and busybox;
  `make check-oneplus6` checks both, the header values and the DTB IDs. (This was taken
  to explain the logo with `fastboot boot`; **2026-11-28: it doesn't**, see below. And
  Mobian's extra panels come from its newer initramfs-tools, not only from plymouth.)
- **Not explained:** why the flashed system went back to fastboot. It would not be the
  panel driver alone (it loads from the root filesystem too). `successful: no` suggests
  the boot never got to `qbootctl.service`, early in userspace (unless that failed).
  Open suspects: kernel 6.12.117 (never seen running on this phone by us; its
  `CONFIG_PANIC_TIMEOUT=-1` reboots at once on a panic), or an early reboot loop in
  userspace (droid-juicer rewrites `boot` and reboots).
- QEMU (arm64 `virt`, root disk on USB storage): the failed image's kernel, initrd and
  root filesystem boot to a login prompt, so the generic initramfs → root → systemd path
  works. This says nothing about the phone's hardware.

**2026-11-28** (owner):

| Step | Result |
|---|---|
| `fastboot boot` of Mobian's boot image and of our new one (6.12.117 + panel driver) | both: logo only → **`fastboot boot` shows nothing on this phone**, whatever the image |
| Test A (TWRP): ext4 on `userdata` after the failed boot | never grown, 976306 blocks |
| Test A: `boot_a` | hash = the file we flashed → our boot of 2026-11-27 **died before systemd / droid-juicer** |
| Mobian weekly `sdm845-phosh-20261122`, flashed their way | **boots to Phosh; Wi-Fi and Bluetooth up** |
| On that system | `uname -r` = `6.12-sdm845`; `linux-image-6.12-sdm845` 6.12.90-1 from repo.mobian.org `forky/main` (priority 700); no 6.12.117 offered |

- Mobian's working images are built on **`forky`**. We stay on trixie (ADR 0001); the
  kernel is pinned to **6.12.90-1 from Mobian's `trixie`** (owner; ADR 0013). `trixie`
  and `forky` list the same `.deb` (same file name and SHA-256, checked 2026-11-28).
- Rebuilt the first-boot image with it: `make check-oneplus6` all passed (new: the kernel
  version in `boot.img` and the package list, and the pin in the rootfs); the
  2026-11-27 boot image fails the new kernel check.
- QEMU (arm64 `virt`, root on USB storage, snapshot): the new kernel, initrd and root
  filesystem boot to `lpl login:`; root mounted, remounted read-write, growfs ran.
  Qualcomm services fail there (no hardware). Says nothing about the phone's hardware.
- Reference saved from the running Mobian (owner): `~/lpl-backups/mobian-ref.txt`
  (package versions, cmdline, fstab, droid-juicer status, modules, kernel log; holds the
  serial number, never into git). From it:
  - kernel `#6.12.90-1`; the package versions match the `forky` ones assumed below.
  - `/proc/cmdline` starts with the boot image's arguments; the bootloader appends
    `androidboot.*`, `dm=…` and `root=/dev/dm-0`. The `mobile-root` script sets the real
    root; ours is the same script.
  - Working boot, kernel time: initrd `/init` 4.5 s, display driver `msm` 5.0-6.0 s,
    root mounted 6.1 s, systemd 7.5 s.
  - **A working boot logs `DSI PLL(0) lock failed` and kernel warnings with call traces**
    while `msm` loads. Seeing them on our boot does not by itself explain a failure.
  - Its initrd (28 MB, rebuilt on the phone) also loads `qcom_spmi_rradc`, which neither
    shipped boot image has, so the first boot doesn't need it.
  - `/etc/initramfs-tools` has no extra hooks or scripts.

**2026-11-28, first flash of the 6.12.90-1 image** (owner; commit ef3edcc, green manual
CI run 46147392213; fastboot 28.0.2):

| Step | Result |
|---|---|
| `fastboot -S 100M flash userdata …rootfs.img` | **failed** on chunk 2 of 17: `don't care size … is not a multiple of the block size 4096`, then `FAILED (remote: 'Error: Last flash failed : Bad Buffer Size')` |

- Cause: the rootfs file was 3998951424 bytes, 2048 more than its ext4 filesystem (the
  size of the image partition). Fixed in the recipe (cut to a multiple of 4096) and in
  `make check-oneplus6`. For that day's flash: a copy cut to 3998949376 bytes
  (`…rootfs-4k.img`), byte-identical up to the end of the filesystem.
- **This may explain 2026-11-27** (same recipe, so the same file size, same command): a
  `userdata` that got only the first part would leave an ext4 superblock that never grows
  and a root filesystem that can't boot. Not confirmed: we don't have that day's fastboot
  output.

**2026-11-28, second flash** (owner; the `…rootfs-4k.img` copy, `boot.img` as above):
**boots.** Checked over SSH (Wi-Fi) the same day:

| What | Result |
|---|---|
| Flash | no errors; screen filmed by the owner |
| Boot | to the terminal on the phone; last boot 11 s kernel + 4.5 s userspace |
| droid-juicer, root filesystem | firmware extracted (`status.json`); `/` grown to 109 GB (`sda17`) |
| Failed units | only `lpl-usb-gadget.service` |
| Display, touch | `DSI-1` 1080×2280, scale 2.5; Mesa GLES loaded; `Synaptics S3706B`; nav bar + on-screen keyboard in a screenshot |
| Wi-Fi, SSH | `phonectl wifi connect` on the phone, DHCP, DNS; key login from the laptop |
| Others | Bluetooth controller powered; battery 100 % `Full`; sound card `sdm845 - OnePlus 6` (no sound played yet) |
| DSPs | adsp, slpi, modem running; cdsp offline, **as on Mobian** (`segment outside memory range` in its log) |
| **USB network** | **fails.** The kernel has a built-in gadget (`CONFIG_USB_ETH=y`, `g_ether`, EEM + RNDIS) that holds the USB controller, so our service fails. The laptop saw `0525:a4a2`; its driver was `cdc_eem` twice, then (probe timeout) `cdc_subset` with no traffic; after a replug the phone didn't enumerate at all (cause unknown) |
| **Clock** | **wrong** (April 2026; RTC says 1970): the image has no NTP client |

- Later that day, on the running phone: releasing `g_ether` and restarting our service
  made SSH over USB work, also after a cable replug. A scan found Bluetooth devices; the
  browser opened and rendered a page. Details: first-boot checklist.
- The same image recipe boots once `userdata` is written completely, so the partial flash
  is the likeliest cause of 2026-11-27 and **6.12.117 has not been shown to be bad** on
  this phone (ADR 0013).

**2026-11-28, third flash** (image of `1008c2d`, green CI run 46159077372, flashed by
the builder at the owner's request):

| What | Result |
|---|---|
| Flash | no `error:` / `FAILED`, 17/17 `userdata` chunks |
| SSH over USB | **works on the fresh image**, no manual step (`usb-gadget: released gadget.0 from the kernel's g_ether`) |
| First boot | screen went dark: **`droid-juicer` failed** (`No such file or directory`). It started at 10.30 s; udev had the Android partitions ready at 10.37 s. No firmware, so no GPU (sway: `Failed to create renderer`), `getty@tty1` failed |
| `systemctl restart droid-juicer` (over USB) | extracted the firmware and rebooted; then `running`, no failed units, graphics up |

- Fix: drop-in `droid-juicer.service.d/lpl-wait-for-partitions.conf` (`udevadm settle`),
  checked by `make check-oneplus6`. **Not yet seen on a first boot.**
- Same image, later: with Wi-Fi the clock set itself; restart with `lock_on_start=yes`
  shows the PIN pad first and brings Wi-Fi, USB SSH and the clock back by itself.
- The same race probably caused the extra restarts of the first successful boot (their
  logs are gone).
- On an image without the fix: if the screen goes dark on the first boot, restart the
  phone, or over USB `systemctl restart droid-juicer` as root (`ssh root@10.66.0.1`;
  images before ADR 0020: `sudo …` as `phone`).

**2026-11-28, fourth flash: kernel 6.12.117 test** (branch `test/kernel-6.12.117`,
`6fc9920`, green run 46170217480; flashed by the builder at the owner's request):

| What | Result |
|---|---|
| Flash, boot | no errors; boots to the terminal, `uname` `#6.12.117-1`, no failed units |
| `droid-juicer` (with the udev wait) | worked on the first boot, first try (one boot; also a slower one) |
| USB SSH, graphics, DSPs, sound card, Bluetooth | up |
| **Storage** | **UFS errors from about 6 s of kernel time on (not 13 s, as first written: that was the journal's receive time), every few seconds** (`ufshcd_check_errors: saved_err 0x4 saved_uic_err 0x42`), recovered by host and device resets. No I/O or filesystem errors seen. **Don't use this kernel** |

- The same phone logged no such errors with 6.12.90 (ours or Mobian's).
- It may also have played a part on 2026-11-27 (that was 6.12.117 too); not shown.

**2026-11-28, fifth flash: back to 6.12.90** (saved image of `1008c2d`,
`out/oneplus6-known-good-1008c2d/`): flashed without errors. `droid-juicer` failed on the
first boot again (same error; this image lacks the udev wait), `systemctl restart` fixed
it. Then `running`, no failed units, graphics, DSPs and USB SSH up, **no UFS errors**
(checked in the first minute after the restart; on 6.12.117 they began at about 6 s).
`lock_on_start=yes` set again.

**2026-11-28 23:34, a plain `sudo systemctl reboot` crashed** (6.12.90 image + that
day's files, run over SSH): screen `QUALCOMM CrashDump Mode`, USB `05c6:900e`. The
journal ends at `System is rebooting` (no pstore), so the cause is unknown; the
restarts before it that day worked. Recovery below; afterwards the system ran normally,
no filesystem or UFS errors.

**2026-11-29, reflash with UI round 1** (`f99cd50`, green CI run 46246936506; flashed by
the builder at the owner's request). **First boot clean, no manual step:**

| What | Result |
|---|---|
| Flash | no errors, 17/17 `userdata` chunks |
| `droid-juicer` (udev wait) | started 10.3 s, wrote the boot image 22.5 s, rebooted by itself |
| SSH host keys | made on the first boot (11.5 s), new fingerprint, same after the reboot |
| Result | terminal, status and nav bars, unlocked (first-boot image); no failed units, no UFS errors; USB SSH; time zone set (clock right only once a network is there) |

- **Lag after the next restart** (with lock on start): the screen off/on at start-up left
  the display driver failing on every frame (`ctl start interrupt wait failed`, from
  24 s on; every update slow, pink shifted picture). Power off / on cleared it (0 errors).
  The start-up off/on is removed (ADR 0018). Logs `~/lpl-firstboot/lag-2026-11-29/`.
- Afterwards `lock_on_start=yes` set by hand. The saved copy of this image
  (`oneplus6-known-good-f99cd50`) was replaced the same day: it still had the start-up
  off/on ([saved images](#saved-images-to-flash-again)).

**2026-11-29, kernel 6.18.61-1 test** (branch `test/kernel-6.18.61`, image of `7bd60e8`,
green run 46275054556; flashed by the builder at the owner's request, 17:53):

| What | Result |
|---|---|
| Flash, boot | no errors, 17/17 `userdata` chunks; boots to the terminal, `uname` `#6.18.61-1` |
| First boot | **`droid-juicer` failed** (`Invalid argument`): no firmware, 3 failed units, DSPs and sound card absent. It tries only filesystems the kernel already lists, and FAT is a module in 6.18 |
| `modprobe vfat`, `systemctl start droid-juicer` (over USB) | extracted the firmware and rebooted; then `running`, no failed units. Drop-in on the branch (`7bd60e8` doesn't have it) |
| **Storage** | **no UFS, I/O or ext4 errors**: about 17 min of one boot (counted in `dmesg`), with 2 GiB written and read back (same checksum) and 20 GiB read; then a second boot |
| Display, GPU | no driver errors; GPU firmware loads from the root filesystem (the first try, in the initrd, fails and is retried) |
| Wi-Fi, browser, keyboard, Power button | work (owner) |
| Speaker | test sound heard (owner). The browser is silent: nothing routes the default ALSA device to the speaker (no sound server) |
| USB SSH | up, again after a replug |
| Reboot with `lock_on_start=yes` | PIN pad, unlock works; Wi-Fi reconnects by itself; `running`. Shutdown took about 40 s with Wi-Fi driver warnings: the modem DSP stops first (`timeout waiting for ssctl service`), then `ath10k` times out |
| Not checked | suspend, battery drain, Bluetooth use, a long run |

- Also seen: `cdsp` fails to start (`-22`), as on 6.12; `ath10k` `failed to install key`
  while roaming, as on 6.12. UFS disk letters changed between boots (`sda` / `sdb`):
  use UUIDs or `by-partlabel`. `/sys/fs/pstore` exists now (empty).
- The journal lost this boot's early lines when the clock jumped from April (known,
  checklist #6): count kernel errors in `dmesg`. Logs `~/lpl-firstboot/kernel-618/`.

**2026-11-30, before the first 6.18 flash from `main`** (`81574fb`; green arm64 run
46374058984, local first-boot build checked): on the old system 0 UFS / I/O / ext4 error
lines in the kernel logs of its 3 boots; user export taken and copied to the laptop.

**2026-11-30, first 6.18 flash from `main`** (`81574fb`; flashed by the builder at the
owner's request, 09:00; slot a):

| What | Result |
|---|---|
| fastboot sees the phone | not at first (no USB event at all); it appeared a few minutes later, after the owner was asked to replug / check the cable |
| Flash | no `error:` / `FAILED`, 18/18 `userdata` chunks |
| First boot | **clean, no manual step**: `droid-juicer` extracted the firmware with `vfat` loaded by the drop-in, wrote the boot image and rebooted by itself. `bootmac-bluetooth` failed once in that first boot (no firmware yet), not afterwards |
| After it | `uname` `6.18-sdm845` `#6.18.61-1`, `running`, no failed units, `/` 109 GB; terminal, bars, keyboard; `cdsp` offline as before |
| After a reflash (below) | passwords, Wi-Fi, `phonectl user import` (font size and git history back; no own apps or extra packages), `lock_on_start=yes`: all worked. The font applied after the restart |
| Restart (owner) | PIN pad and unlock, Power button, font, keyboard, launcher, browser work; Wi-Fi reconnects; speaker test sound heard |
| Storage, display | no UFS, I/O or ext4 errors; no display driver errors |
| **Sound card** | **missing on the second boot** ("no soundcards"; `deferred probe pending: msm-snd-sdm845`, no APR devices), also after `systemctl restart pd-mapper`; **present after the next restart**. Intermittent; TASKS |
| Not checked | suspend, battery drain, Bluetooth use |

Test sound, as `phone`: `alsaucm -c hw:0 set _verb HiFi set _enadev Speaker`, then
`speaker-test -D plughw:O6,2 -c2 -t wav -l2`.

**2026-11-30, reboot test for the missing sound card** (builder, over USB; image
`81574fb`): 24 `systemctl reboot`s. One boot without a sound card (fixed by re-connecting
the audio DSP's QRTR channel, TASKS), 22 with, and **the 24th crashed into `CrashDump
Mode` about 26 s after the kernel started** (the laptop saw the USB network go at that
point, then `05c6:900e`). Temporary kernel probes and the new link-check service were
installed; the service acts only after about 38 s. The owner restarted it by hand (table
below); then `running`, sound card present, no storage errors (ext4 journal recovery
only). The clock was behind until the network time came.

**2026-12-01, flash of `227fcf5`** (firewall, mobile data, SMS; green arm64 run
46744820911, local first-boot build of the same commit checked; flashed by the builder at
the owner's request, 22:51; slot a):

| What | Result |
|---|---|
| Before | the laptop didn't see the phone on USB (flaky link, TASKS): export and pstore over Wi-Fi; fastboot was seen after the owner entered it by keys |
| Flash | no `error:` / `FAILED`, 19/19 `userdata` chunks |
| First boot | clean, no manual step; second boot `running`, no failed units, `/` 109 GB, sound card, 0 storage errors |
| After a reflash | passwords, Wi-Fi, import (font, weather app with history, `curl` + `locales`), Claude Code by its install script, `lock_on_start=yes`, restart: PIN pad (owner: all good) |
| Firewall, modem | loaded at boot; modem with its net port on every clean boot; SIM, LTE, data, SMS, suspend: [note](notes/mobile-data-research.md#answers-on-the-phone-2026-12-01-session-34) |
| USB network | dropped once more about 10 min after a boot (TASKS); a restart brought it back |

Afterwards `modem.py` synced (MTU fix `5441f69`). SSH: `-o UserKnownHostsFile=out/known_hosts_227`.

**2026-12-05, flash of `7f03e71`: kernel 6.18.65-1 + the trimmed package list** (ADR 0013;
green arm64 run 47546735741; local first-boot build of the same commit checked, same
package list, byte-identical kernel + DTB; flashed by the builder at the owner's request,
19:07; slot a):

| What | Result |
|---|---|
| Before | export + a full private copy of `/home/phone` and of the root-side settings (`out/phone-backup-2026-12-05/`); `out/oneplus6-227fcf5/` checked complete (checksums, that commit's own `check-oneplus6`) |
| To fastboot | `systemctl reboot --reboot-argument=bootloader` over SSH (systemd 257 refuses `systemctl reboot bootloader`: "Too many arguments") |
| Flash | no `error:` / `FAILED`, 18/18 `userdata` chunks |
| First boot | clean, no manual step: `droid-juicer` extracted, rewrote `boot_a`, rebooted by itself |
| After it | `#6.18.65-1`, `running`, no failed units; kernel and `alsa-ucm-conf` from Mobian (`/usr/share/lpl/pinned-packages.txt`); no UFS / I/O / ext4 errors; sound card (`lpl-adsp-link` didn't act); USB LPM property in the live DTB, laptop sees `bcdUSB 2.00`; zram 3.7 G; DSPs as before (cdsp offline); no NetworkManager |
| Wi-Fi, mobile data, SMS | Wi-Fi from the saved iwd profile; LTE, data with IPv4 + IPv6 traffic (APN from the saved `modem.conf`); an SMS saved (ID 6), "New SMS", nothing of it in the journal |
| After a reflash | passwords (owner), import (`curl` + `locales` installed as root first: no password prompt), SMS store and Claude Code put back from the home copy, `lock_on_start=yes` |
| Restart | about 5 s (6.18.61: about 40 s); PIN pad; everything above back by itself (data off: by design); netconsole had the whole shutdown, to `reboot: Restarting system` |
| netconsole | first time on the phone: on, lines on the laptop within milliseconds; the laptop's USB interface name changed with the flash (`enx…`), the broadcast still arrives |
| Overnight soak (12-05 20:34 → 12-06 09:04) | on battery, locked, data + Wi-Fi on; read over Wi-Fi after one Power press (asleep, Wi-Fi doesn't answer: expected): **one suspend all night, no self-wake**, woken by Power (IRQ 185); 3126 → 2736 mAh, **~31 mA** (6.18.61: ~28 mA over an hour); no failed units, no UFS / I/O / ext4 errors; sound card, LTE and Wi-Fi back. On each resume `wlan0: failed to remove key … (-110)` and `HS-PHY not in L2` (also on 6.18.61) |
| **Found: no suspend at 100 %** | the battery gauge (`bq27411`) says `Full` for minutes after an unplug while the charger says `online=0` and the phone draws 110-270 mA; `phonectl` took `Full` as external power, so locked + dark it never suspended. Not the kernel. Fixed in `phonectl` (a charger's `online` decides) |

SSH after this flash: `-o UserKnownHostsFile=out/known_hosts_7f0 -o HostKeyAlias=10.66.0.1`.

**2026-12-06, first flash of a release image: `17e5eea`** (ADR 0022; **from CI's release
assets**, pre-release `oneplus6-release-17e5eea-run47651774370` of green manual run
47651774370: downloaded with `gh`, both checksum files OK, `check-oneplus6` passed here;
no local build; flashed by the builder at the owner's request, 14:57 CET; slot a):

| What | Result |
|---|---|
| Before | export, full private copy of `/home/phone` (2937 entries, as on the phone) and root-side settings in `out/phone-backup-2026-12-06/` |
| To fastboot | over SSH, 9 s; netconsole had the old system's whole shutdown (`Restarting system with command 'bootloader'`), no CrashDump |
| Flash | no `error:` / `FAILED`, 17/17 `userdata` chunks |
| First boot | clean: droid-juicer extracted, rebooted by itself; second boot up about 1 min after the flash |
| Nothing baked in | the laptop's key refused for `phone` and root; no `authorized_keys` anywhere; `1234` matches neither password; no wayvnc, no netconsole files; `lock_on_start=yes`; sshd reads only `/etc/ssh/authorized_keys/%u`; sysctls 0 / 1 |
| First start (owner) | "Choose a PIN" twice, then `phonectl setup`: admin password twice; markers removed, `lpl-first-start` lines |
| Wi-Fi without root | `phonectl wifi connect NETWORK` (owner) |
| `phonectl ssh import gh:USER` | **failed on the first try**, worked on the second (likely cause: the clock, below); the laptop's key, fingerprint checked |
| `phonectl ssh pair` + `make pair` over USB | a throwaway key: added after the owner's `y`, logged in with it, port 2223 closed after; removed again as root (`ssh-keys.py remove`) |
| Root over SSH | the laptop's key put into `/etc/ssh/authorized_keys/root` by the owner with `sudo` (step 4 of [after a release flash](#after-a-release-flash)) |
| Import etc. | `curl` + `locales` as root, then `user import` (apps, font, history, packages); SMS store (6) and Claude Code put back from the home copy |
| Mobile data | `phonectl data apn …` + `data on` without root: LTE, IPv4 + IPv6 HTTPS over `qmapmux0.0` |
| SMS | a new one saved once (ID 7, after the restored 6), "New SMS", nothing of it in the journal or `sway.log` |
| Sound | a test tone on the speaker: clean (owner) |
| Suspend | unplugged, Power: locked, suspended 80 s; **one Power press** (IRQ `pm8941_pwrkey`) → PIN pad (owner); data still on |
| USB network | after the replug: `configured`, DHCP, ping, `bcdUSB 2.00` |
| Health | no failed units, no UFS / I/O / ext4 errors, sound card on the first boots |
| **Found: the clock at the first start** | the release image starts with the clock in **April 2026** (systemd's built-in floor; no RTC time, no saved clock yet), until time sync: here 41 s after Wi-Fi came up (the first NTP server timed out). GitHub's certificate is valid from 2026-10-30, so `ssh import` (HTTPS) fails in that window. The first-start journal lines are dated April. TASKS |

SSH after this flash: `-o UserKnownHostsFile=out/known_hosts_17e -o HostKeyAlias=10.66.0.1`
(Wi-Fi: `root@` the phone's Wi-Fi address). The phone's time zone is `Etc/UTC` (release image) until
`phonectl timezone` is set.

**2026-12-07, the first public release: `cabebfa`** (pre-release
`oneplus6-release-cabebfa-run47688506682` of green manual run 47688506682; downloaded with
`gh`, both checksum files OK, `check-oneplus6` passed here incl. `/usr/lib/clock-epoch`
2026-12-06 19:10 UTC; flashed by the builder at the owner's request, 09:46 CET, slot a;
done the way a newcomer would, from the README quick start and this runbook):

| What | Result |
|---|---|
| Before | export, full private copy of `/home/phone` (2736 entries, as on the phone), root settings, in `out/phone-backup-2026-12-07/` |
| To fastboot | `systemctl reboot --reboot-argument=bootloader` over SSH, 8 s |
| Flash | no `error:` / `FAILED`, 17/17 `userdata` chunks; `erase userdata` asks "Did you mean to fastboot format…" (harmless) |
| First boot | clean: firmware boot from +18 s, its restart at +37 s, the second boot at +61 s |
| **Clock before time sync** | **at the build time**: `System time advanced to timestamp on /usr/lib/clock-epoch: 2026-12-06 19:10:19 UTC`; both boots' journals start there (not April); the owner's `timedatectl` before Wi-Fi said so too. Time sync about 2 min after Wi-Fi (the first server timed out) |
| First start (owner) | PIN twice, admin password twice, time zone left at UTC (Enter); later `phonectl timezone` over SSH without the admin password |
| Wi-Fi without root | `phonectl wifi connect`: no `sudo` line; the first association timed out in the handshake, iwd connected by itself 19 s later |
| `ssh import gh:USER` | worked first time (after time sync this time, so not a test of HTTPS before sync; `make test-release` covers that) |
| `ssh pair` + `make pair` over USB | a throwaway key: added after `y`, login with it, port 2223 closed after; removed (`ssh-keys.py remove`), refused afterwards |
| Root over SSH | step 4 of [after a release flash](#after-a-release-flash), by the owner on the phone |
| Nothing baked in | only the imported key in `/etc/ssh/authorized_keys/`, no `authorized_keys` elsewhere; `1234` matches neither password (libcrypt); `lock_on_start=yes`; no wayvnc, no netconsole files or setting; sshd: keys only from `/etc/ssh/authorized_keys/%u`, no password login; sysctls 0 / 1; `running` |
| Import etc. | `curl` + `locales` as root, `user import` (apps, font, git history); SMS store (7) and Claude Code from the home copy |
| Mobile data | `data apn` + `data on` without root: LTE, HTTPS over IPv4 and IPv6 on `qmapmux0.0` |
| SMS | a new one saved (8), "New SMS", nothing of it in the journal or the session logs |
| Sound | speaker test sound clean; headphones: default output switched by itself, clean; browser video in the headphones, then on the speaker after unplugging (owner) |
| **Found: USB stuck after a drop** | 1 s after the first `data on` the laptop logged `usb1-port9: disabled by hub (EMI?)`, then `unable to enumerate`. On the phone dwc3 then said `failed to enable ep0out` at every unplug / suspend, and **every suspend failed** (`dwc3 … failed to suspend: error -11`, `systemd-suspend.service` failed): the screen went dark and one press brought the PIN pad, but the phone hadn't slept. A gadget rebind didn't help; a restart fixed the phone; that laptop port still couldn't enumerate it, another port could. `data on` with USB in again (other port): no drop. TASKS |
| Suspend (after the restart) | unplugged, Power: suspended 82 s, **one Power press** (wake IRQ 189) → PIN pad (owner); data still on |
| USB network | after the replug: `configured`, DHCP, ping |
| Health | no failed units, sound card, `#6.18.65-1` |

SSH after this flash: `-o UserKnownHostsFile=out/known_hosts_cabebfa -o HostKeyAlias=10.66.0.1`.

## Screen dark, `CrashDump Mode`, or the phone seems dead

| Laptop (`lsusb`) | Meaning | Do |
|---|---|---|
| `05c6:900e`, screen says CrashDump | the system crashed | hold **Power** alone ~20-30 s |
| `05c6:9008`, screen black | Qualcomm emergency download mode (EDL); looks off. On 2026-11-28 Power + Volume up held ~10 s in CrashDump led here | unplug USB, hold **Power** alone ~20-30 s, then Power ~3 s |
| `18d1:d00d` | fastboot | `fastboot reboot` |
| `1d6b:0104` | our system runs (a black screen may be the panel) | press Power twice; `ssh phone@10.66.0.1` |
| nothing; laptop log `usbN-port…: unable to enumerate USB device` (after `disabled by hub (EMI?)`) | that laptop port gave up on the phone (2026-12-07) | another laptop port or cable. If the phone's suspend fails since (`journalctl -k`: `dwc3 … failed to suspend: error -11`), restart the phone |

On 2026-11-28 holding Power alone ~20 s booted the phone from EDL. Don't use flashing or
"unbrick" tools for either mode.

### netconsole: the last kernel lines before a CrashDump (dev images)

The journal (written every 30 s) and pstore (wiped by CrashDump) lose the last lines
before a crash; 3 of the 4 CrashDumps so far came at a reboot or shutdown. netconsole
sends each kernel line over the USB network to the laptop as it is printed. **Dev images
only** (own builds, first-boot and `lpl-enchilada`; never in a release image: `release.sh`
and `check-oneplus6` fail), **off by default**, images from session 45 on.

1. Laptop, in the repo, and leave it running (it survives the phone's reboots):
   `make netconsole` → `out/netconsole/<start>.log` (`latest.log` points to it), each
   line with the laptop's time and the sender, written through at once.
2. Phone, as root: `/usr/share/lpl/netconsole.sh on` (to the USB link's broadcast
   10.66.0.255: reaches the laptop whatever DHCP address it got), or `on 10.66.0.9` (the
   laptop's address: `ip -br addr | grep enx` on the laptop). It is saved as `netconsole=`
   in `/etc/lpl/device.conf`, so it comes on again at every boot as soon as `usb0`
   appears (`lpl-netconsole.service`, started by udev). `status`, `off`.
3. Check: the laptop log shows `lpl-netconsole: on, usb0 -> …`; as root on the phone
   `echo "<4>hello" > /dev/kmsg` shows up there too.
4. After a CrashDump: copy the laptop's log next to the crash notes
   (`out/phone-notes/crashdump-…/`) and put its last lines into TASKS' CrashDump item.

Nothing arrives: the laptop's firewall (UFW: `sudo ufw allow in on enx… to any port 6666
proto udp`), the link (`ping 10.66.0.1`), `netconsole.sh status` on the phone.
Limits: USB only (not Wi-Fi); kernel messages up to the console log level (`loglevel=7`
on the cmdline: all but debug); lines after the USB controller itself shuts down, at the
very end of a reboot, don't arrive; a hang below Linux prints nothing, so the last line
only says how far Linux got. **While it is on, `lpl-usb-gadget` leaves the gadget up at
shutdown** (else `usb0` would go first): the shutdown path is a little different from a
phone without it, keep that in mind when counting CrashDumps. A phone flashed before
session 45 has no netconsole: it needs a newer dev image, or the three files of
`image/devices/oneplus-enchilada/overlay-dev/` plus the new `usb-gadget.sh` copied by hand
(owner's go; then `systemctl daemon-reload` and `udevadm control --reload`, never `udevadm
trigger` on `net`). Tested in the VM over a fake USB controller (`tests/netconsole.sh`),
not yet on the phone.

### Saved images (to flash again)

On the dev host, in git-ignored folders (**`make clean` deletes them**). Each replaces
everything on the phone. The saved
`81574fb` (6.18) and `4f91316` (6.12, the way back) were deleted to free disk (owner,
2026-12-05): there is no saved 6.12 image any more; rebuild one from `4f91316` if needed.
Since 2026-12-06 a saved release set is CI's release assets as flashed (step 0); a saved
first-boot set is a local build of a commit whose arm64 run is green.

| Folder | What | State |
|---|---|---|
| **`out/oneplus6-release-cabebfa/`** release (6.18) | `main` at `cabebfa` (the first public release), kernel 6.18.65-1, **CI's release assets** (pre-release `oneplus6-release-cabebfa-run47688506682`; only the compressed rootfs left out, still on GitHub) | **known good: flashed 2026-12-07, the release first start and all on-phone checks passed** ([log](#real-phone-log)), `SHA256SUMS.release-cabebfa` (the images), `SHA256SUMS.assets-run47688506682` (the assets as downloaded), `check-oneplus6.txt`. A release image: after flashing, [after a release flash](#after-a-release-flash) |
| **`out/oneplus6-7f03e71/`** firstboot (6.18) | `main` at `7f03e71`, kernel **6.18.65-1**, trimmed package list | known good: flashed 2026-12-05, all on-phone checks and the overnight soak passed, `SHA256SUMS.firstboot-7f03e71`. **Local build** (`check-oneplus6` passed; same package list as green run 47546735741, kernel + DTB byte-identical): flashing it needs the owner's explicit OK. The dev image (key, `1234`, netconsole) |

The `227fcf5` set (6.18.61-1, the last image with that kernel) and the old CI downloads
were deleted (owner, 2026-12-06, disk); the `17e5eea` release set too, replaced by
`cabebfa` (owner, 2026-12-07).

```sh
d=out/oneplus6-release-cabebfa                             # or out/oneplus6-7f03e71
(cd "$d" && sha256sum -c SHA256SUMS.release-* 2>/dev/null || sha256sum -c SHA256SUMS.firstboot-*)   # intact?
```
Then [step 5](#5-flash) with `N=$d/lpl-enchilada-release` (or `$d/lpl-enchilada-firstboot`). Afterwards: new SSH host
key (`ssh-keygen -R`, step 5); the release set then needs [its first start](#after-a-release-flash);
the first-boot set needs `lock_on_start=yes` and Wi-Fi by hand, and holds the building
laptop's SSH public key and time zone: don't pass it on.

## Differences to Mobian's image

Compared 2026-11-28: our new first-boot `boot.img` against Mobian's
`boot-enchilada.img` of 2026-11-22 (both initrds unpacked), plus trixie and forky
packages. Mobian's boot image is the shipped one, before droid-juicer rebuilds it on the
phone.

**Identical:** kernel `Image` (byte for byte), DTB (byte for byte), boot header values,
the initramfs `init`, `scripts/local`, both `mobile-root` scripts, `scripts/init-top/udev`,
`initramfs.conf`, and all 121 modules our initrd has. UFS and ext4 are built into the
kernel.

**In the boot image** (what can matter before the root filesystem is mounted):

| What | Ours | Mobian | Could it matter? |
|---|---|---|---|
| cmdline | `console=tty0`, `lpl.scale=2.5` | `splash` | `console=tty0` is the one argument we add that the kernel acts on (text on the screen). The rest of the cmdline is the same (`mobile.root` UUID differs per image). Low, untested on the phone |
| initramfs-tools | 0.148.4 (trixie) | 0.151 | the cause of the next two rows |
| modules | 121 | 134: + panels of other phones (ebbg, himax, lg, 2× novatek, raydium, s6e3fa7, s6e3fc2x01 = 6T, visionox), `display-connector`, `simple-bridge`, `gud`, `fuse` | no: this phone's panel (`panel-samsung-sofef00`) is in both |
| simple framebuffer | — | `init-top/simple-framebuffer`, extra `modprobe` in `scripts/functions` | no: `simpledrm` is built in and the DTB has no `simple-framebuffer` node |
| plymouth | — | in `init-premount`, `init-bottom`, `panic`; draws the splash from the initramfs | only through the display: it opens the screen early, we show the text console. Untested |
| fsck | **none** (`fsck not present, so skipping root file system`) | `e2fsck`, `logsave` | no boot blocker: the root filesystem is mounted unchecked (QEMU boots). Likely because debos writes `/etc/fstab` after our initrd is built |
| NTFS hooks | — | `ntfs_3g` scripts | no |
| compression | gzip (`zstd` not installed) | zstd | no: the kernel unpacks ours in QEMU |
| udev / systemd | 257.13 | 262.2 | possible: udev loads the modules in the initramfs; small rule differences (`rtc`/`ptp` groups, loop/dm properties) |
| busybox, kmod, glibc, klibc | 1.37.0, 34.2, trixie | 1.38.0, 34.3, forky | unlikely |
| firmware in the initrd | same GPU files | + `a640_gmu.bin` | no (another GPU) |

**In the root filesystem** (matters only after the initramfs). Our versions are from the
build. Mobian's were read from the phone, except `mobian-tweaks-common`,
`mobile-usb-networking` and the modem services (package index):

| Package | Ours (trixie) | Mobian (forky) | Boot-relevant difference |
|---|---|---|---|
| `sdm845-support`, `qcom-support-common` | 0.3.3 | 0.3.4 | none: same dependencies and files apart from docs |
| `mobian-tweaks-common`, `mobile-usb-networking` | 0.6.1, 0.0.4 | same | none |
| `qcom-phone-utils` | 0.4.2 | 0.4.5 | initramfs `mobile-root` scripts identical; `qcom-firmware` hook rewritten, same list for sdm845; `zz-qcom-bootimg` gains `--force`; new `qcom-backup-boot`; modem scripts changed |
| `droid-juicer` | 0.4.0 | 0.4.3 | unit adds `Wants`/`After=modprobe@vfat.service` (vfat is built into this kernel) and debug logging; enchilada config identical |
| `qbootctl` | 0.2.2-1 | 0.2.2-2 | unit only gains a skip condition for phones without A/B slots |
| `systemd` / `udev` | 257.13 | 262.2 | five major versions |
| `rmtfs`, `tqftpserv`, `protection-domain-mapper`, `qrtr-tools` | 1.1, 1.1, 1.0, 1.1 | 1.3, 1.3, 1.1, 1.2 | modem DSP / Wi-Fi, not early boot |
| `firmware-qcom-soc`, `firmware-atheros` | 20250410 | 20261019 | loaded after boot (Wi-Fi etc.) |

Not compared: configuration files in Mobian's root filesystem that no package above owns.

## Next phone step

Done 2026-12-07: the first public release (`cabebfa`) is on the phone, flashed from the
README and this runbook as a newcomer would; its first start and the checks passed
([log](#real-phone-log)). For the next flash:
[before](#before-a-reflash-save-what-is-on-the-phone), step 0 (manual run, download, both
checksums), step 5 (stop at any `error:` or `FAILED`), then
[after a release flash](#after-a-release-flash) (a local first-boot build:
[after a reflash](#after-a-reflash), and the owner's OK first).

### Before a reflash: save what is on the phone

A flash replaces everything on the phone. On the laptop, as late as possible before it
(address: USB `10.66.0.1`, or the Wi-Fi one). The `root@` lines need the laptop's key in
root's file (a dev image has it; a release image after [step 4](#after-a-release-flash)):

```sh
P=10.66.0.1; umask 077; mkdir -p ~/lpl-backups
ssh phone@$P phonectl user export '~/lpl-user-preflash.tar.gz'   # lists what it left out
scp phone@$P:lpl-user-preflash.tar.gz ~/lpl-backups/lpl-user-$(date +%F-%H%M).tar.gz
tar -tzf ~/lpl-backups/lpl-user-*.tar.gz                         # what is in it
ssh phone@$P phonectl wifi status                                # note the network name
ssh phone@$P 'ls -A; du -sh .config .local 2>/dev/null'          # anything else to keep?
```
The archive is private (never into git). Not in it: Wi-Fi passphrases, logins, shell
history, the browser profile, files outside `~/.config/lpl` and `~/.local/bin`.

Then a **full private copy of `/home/phone`** (received SMS in `~/.local/share/lpl/sms/`,
`~/.claude`, the browser profile, everything the export leaves out), as root so nothing
is skipped for permissions, into a git-ignored folder only you can read. Never commit it,
never upload it:

```sh
B=out/phone-backup-$(date +%F); install -d -m 0700 "$B"
ssh root@$P 'tar -C /home -cpf - --numeric-owner phone' > "$B/home-phone.tar"
tar -tf "$B/home-phone.tar" | grep -c . ; tar -tf "$B/home-phone.tar" | grep -E 'lpl/sms/|\.claude/' | head
ssh root@$P 'cd /home && find phone | wc -l'                     # same count as the tar
ssh root@$P 'tar -C / -cpf - var/lib/iwd var/lib/lpl/modem.conf etc/lpl/device.conf var/lib/systemd/pstore' > "$B/root-settings.tar"
cp ~/lpl-backups/lpl-user-*.tar.gz "$B/"                         # the newest export, next to it
(cd "$B" && sha256sum * > SHA256SUMS); chmod 0600 "$B"/*
```
`root-settings.tar` holds the saved Wi-Fi networks with their passphrases, the APN and
`device.conf`: private like the rest. It is for looking things up after the flash (the
APN, a passphrase), not for unpacking over the new system.

### After a reflash

In this order (the import needs the network, and root's password if it installs
packages). The first-boot image starts unlocked. Done like this on 2026-11-30.

1. Wait for the two boots (step 5.3). New host key: `ssh-keygen -R 10.66.0.1` (and the
   Wi-Fi address), also in any other known_hosts file you point ssh at.
2. Passwords: `ssh -t root@10.66.0.1 passwd` and `ssh -t root@10.66.0.1 passwd phone`
   (the lock screen PIN, digits).
3. Wi-Fi: `ssh -t phone@10.66.0.1 phonectl wifi connect 'NETWORK'`.
4. The user layer: `scp ~/lpl-backups/lpl-user-….tar.gz phone@10.66.0.1:`, then
   `ssh -t phone@10.66.0.1 phonectl user import lpl-user-….tar.gz`.
   - Claude Code, if it was on the phone: a reflash removes it and its login. After the
     import, reinstall it with its install script (needs `curl`: as root
     `apt-get install --no-install-recommends curl`), then log in as `phone`
     (`claude`, open the URL on the laptop): manual
     `/usr/share/lpl/agents/claude-code.md`.
5. Lock on start: `ssh root@10.66.0.1 "sed -i 's/^lock_on_start=.*/lock_on_start=yes/' /etc/lpl/device.conf && sync"`,
   then restart the phone: it must start at the PIN pad. The imported font size applies
   from then on.
6. Check: `uname -r`, storage errors in `dmesg`, `cat /proc/asound/cards` (TASKS: the
   sound card is sometimes missing), keyboard, lock, launcher, browser, sound.

### After a release flash

A release image (ADR 0022) has no SSH key, no password and no netconsole; nothing on the
laptop can log in until you add a key **on the phone**. In this order:

1. Wait for the two boots (step 5.3). The phone shows **"Choose a PIN (6 to 12 digits)"**:
   type it twice. Then the terminal runs `phonectl setup`: the **admin (root) password**,
   twice (at least 8 characters, not the PIN). Then, optional, **"Time zone [UTC]:"**: a
   name like `America/New_York` or just the city (Enter keeps UTC; later `phonectl
   timezone NAME`, no admin password). Then the normal tmux session.
2. Wi-Fi, on the phone, no root: `phonectl wifi connect 'NETWORK'` (asks the passphrase).
   The clock: release images from `cabebfa` (the first public one) on start at their
   build time at the latest (`/usr/lib/clock-epoch`; `timedatectl` before Wi-Fi shows a
   time after the build), so HTTPS works before time sync. Time sync can take a few
   minutes when the first time server doesn't answer. **An older image** (`17e5eea`)
   starts in April 2026: before step 3's import wait until `timedatectl` says `System
   clock synchronized: yes`.
3. An SSH key for `phone`, on the phone (admin password): `phonectl ssh import gh:USER`
   (Wi-Fi; check the fingerprints it shows), or over USB `phonectl ssh pair` on the phone
   and `make pair` on the laptop (same fingerprint on both, then `y`). Then on the laptop:
   `ssh-keygen -R 10.66.0.1`, `ssh phone@10.66.0.1` (new host key: keep a known_hosts
   file per flash, `out/known_hosts_<commit>`, e.g. `ssh -o
   UserKnownHostsFile=out/known_hosts_cabebfa -o HostKeyAlias=10.66.0.1 …`; the alias
   lets the same file serve the Wi-Fi address).
4. **Root over SSH from the laptop** (a dev phone only; `make sync` and the tests need it;
   no `phonectl` verb on purpose): copy the laptop's public key and put it into root's
   file with the admin password:
   ```sh
   scp ~/.ssh/id_ed25519.pub phone@10.66.0.1:laptop.pub     # the laptop's key (here: id_rsa.pub)
   ssh -t phone@10.66.0.1 'sudo install -m 0644 -o root -g root laptop.pub /etc/ssh/authorized_keys/root && rm laptop.pub'
   ssh root@10.66.0.1 true
   ```
5. Check it is a release image: `phonectl ssh keys`; `ls -A /root/.ssh /home/phone/.ssh`
   (no `authorized_keys`); `grep lock_on_start /etc/lpl/device.conf` (yes); no
   `/usr/bin/wayvnc`, no `/usr/share/lpl/netconsole.sh`; `cat /etc/ssh/sshd_config.d/00-lpl-release.conf`;
   `sysctl dev.tty.legacy_tiocsti kernel.yama.ptrace_scope` (0, 1); `systemctl --failed`.
6. Then as after any reflash (`B` = the backup folder from
   [before](#before-a-reflash-save-what-is-on-the-phone), `P=10.66.0.1`):
   ```sh
   ssh root@$P 'apt-get update && apt-get install -y --no-install-recommends curl locales'  # the export's "extra packages"
   scp $B/lpl-user-*.tar.gz phone@$P:lpl-user.tar.gz
   ssh -t phone@$P 'phonectl user import lpl-user.tar.gz && rm lpl-user.tar.gz'
   # SMS store and Claude Code from the home copy (streams the whole tar, about 1 min on USB):
   ssh root@$P 'tar -C /home -xpf - --numeric-owner phone/.local/share/lpl/sms phone/.claude phone/.claude.json phone/.local/share/claude phone/.local/bin/claude' < $B/home-phone.tar
   ```
   (Leave out of the `tar` list what the copy doesn't have, else `tar` stops with "Not
   found in archive".) Then `phonectl data apn NAME` + `data on` (no admin password; the
   APN is in `root-settings.tar`), `phonectl timezone NAME` if you skipped it (the
   image's is `Etc/UTC`), sound (speaker, headphones, browser), suspend + one-press wake
   on battery, USB network after a replug, `systemctl --failed`.

### If it fails: evidence

Do this before anything gets reflashed, and don't rebuild (`make image-…` overwrites the
file you compare with). The 6.12 kernel had no pstore; 6.18 has (ramoops region, TASKS CrashDump): look in
`/var/lib/systemd/pstore/` too. Otherwise the film, the filesystem and the slot flags are all there is. A panic
reboots at once (`CONFIG_PANIC_TIMEOUT=-1`). TWRP does show on the screen via
`fastboot boot` (it was used for the backup and test A).

```sh
cd ~/src/linux-pocket-lab
F=out/oneplus6/lpl-enchilada-firstboot.boot.img
# first, before anything changes them: write these down
fastboot getvar all 2>&1 | grep -E 'current-slot|slot-(successful|unbootable|retry)'
# TWRP from slot b: slot a's dtbo is erased and an Android kernel probably needs it
fastboot --set-active=b
fastboot boot ~/Downloads/twrp-3.7.0_11-0-enchilada.img
# size of the root filesystem on userdata, in 4096-byte blocks
adb exec-out 'dd if=/dev/block/bootdevice/by-name/userdata bs=1024 skip=1 count=1 2>/dev/null' |
  python3 -c 'import sys,struct; s=sys.stdin.buffer.read(); print("magic", hex(struct.unpack_from("<H",s,56)[0]), "blocks", struct.unpack_from("<I",s,4)[0])'
# is boot_a still the image you flashed?
adb exec-out "dd if=/dev/block/bootdevice/by-name/boot_a bs=4096 count=$(($(stat -c %s $F) / 4096)) 2>/dev/null" | sha256sum
sha256sum $F
adb reboot bootloader            # not "reboot": Android on slot b could wipe userdata
fastboot --set-active=a
```

If TWRP doesn't come up, hold Power + Volume up to get back to fastboot before Android
starts (it may format `userdata`, and with it the evidence).

| Result | Meaning |
|---|---|
| `magic 0xef53`, `blocks 976306` | root filesystem never grown: boot stopped before (or very early in) systemd |
| `blocks` far larger | systemd ran and grew it: kernel, UFS and initramfs work |
| `boot_a` hash differs from the file | something rewrote `boot_a` (droid-juicer's `zz-qcom-bootimg`): userspace ran |

If the phone falls back to slot b (Android), don't set Android up; go back to fastboot and
run `fastboot --set-active=a` before the next flash.

Reference files (git-ignored, `make clean` deletes them): `out/mobian-ref/` is the boot
image from <https://images.mobian.org/qcom/weekly/>
(`mobian-sdm845-phosh-20261122.tar.xz`, SHA-256 matched its `.sha256sums`; the signature
on that file uses their image key, which we don't have, so it wasn't checked);
`out/phone-2026-11-27/` is the boot image flashed that day.

## 0. Download and check a release

**Flash only images CI built and checked (release assets, checksums verified); a local build needs the owner's explicit OK each time.** (owner, 2026-12-06)

CI attaches the checked **release** image (ADR 0022) to a pre-release
**`oneplus6-release-<commit7>-run<run id>`** under the repo's
[Releases](https://github.com/linuxpocketlab/linux-pocket-lab/releases):
`lpl-enchilada-release.boot.img`, `….rootfs.img.zst` (zstd, about 0.6 GB; split into
`….rootfs.img.zst.partNN` if it were ever over GitHub's 2 GiB per file),
`….packages.txt`, `SHA256SUMS` (the assets as uploaded) and `SHA256SUMS.img` (the
unpacked images, what gets flashed). Take the newest one.

Needs: `gh` logged in (`gh auth login`, also for a public repo), `zstd`, `debugfs`
(package `e2fsprogs`), about 5 GB free. In a clone of this repo, **at the release's
commit** (the 7 characters after `oneplus6-release-`), because the checks compare the
image with the checkout's files; a newer checkout can fail checks that are only
differences in newer files, not a broken download:

```sh
TAG=oneplus6-release-<commit7>-run<run id>          # the pre-release's name
git fetch origin && git switch --detach "$(echo "$TAG" | cut -d- -f3)"   # its commit
D=out/$TAG; install -d "$D"
gh release download "$TAG" -R linuxpocketlab/linux-pocket-lab --dir "$D"
(cd "$D" && sha256sum -c SHA256SUMS) || echo STOP          # the download is what CI uploaded
N=$D/lpl-enchilada-release
if [ -e "$N.rootfs.img.zst" ]; then zstd -d "$N.rootfs.img.zst" -o "$N.rootfs.img"
else cat "$N".rootfs.img.zst.part* | zstd -d -o "$N.rootfs.img"; fi
(cd "$D" && sha256sum -c SHA256SUMS.img) || echo STOP      # the unpacked images are what CI checked
python3 tests/check-oneplus6.py "$D"                        # last line: "all checks passed"
rm -f "$N".rootfs.img.zst*                                  # 0.6 GB back
git switch -                                                # back to your branch
```
Then flash `$N.boot.img` and `$N.rootfs.img` in [step 5](#5-flash), and the release
image's first start follows ([after a release flash](#after-a-release-flash)). The rootfs
image is 3.7 GiB apparent, about 1.7 GiB on disk (sparse).

**Only the release image is attached:** CI's first-boot image carries a throwaway SSH key
whose private half is gone with the runner (no one can log in to it) and the dev PIN
`1234`. A first-boot / dev image is always a **local build**: build the commit CI built
and checked, `make check-oneplus6`, and **ask the owner each time** (say that it is a
local build).

### Maintainers: making a release (CI green)

**Start the arm64 workflow by hand (workflow_dispatch) before flashing and confirm it is
green.** (owner, sessions 15–16) Contributors without write access can't; they take the
newest pre-release above.
The weekly scheduled run is not enough: it builds and checks only the release image and
publishes no pre-release. A manual run (input `firstboot`, default `true`) builds and checks
**both** OnePlus 6 images, and its last step (`scripts/release-assets.sh`) publishes the
release image as the pre-release above.

```sh
git status --short && git log -1 --format=%H     # clean tree; the commit you'll flash
gh workflow run arm64.yml --ref main -f firstboot=true   # test-arm64 + oneplus6, both images (~35 min)
gh run watch "$(gh run list --workflow arm64.yml --event workflow_dispatch --limit 1 --json databaseId -q '.[0].databaseId')" --exit-status
gh run list --workflow arm64.yml --event workflow_dispatch --limit 1 --json headSha,conclusion,databaseId   # same commit, success
gh release list --limit 5                        # its pre-release: TAG for the commands above
```
- In the run, the `oneplus6` job's step "Build OnePlus 6 first-boot image (manual runs)"
  must have run (not skipped), and the check step lists `== lpl-enchilada-release` and
  `== lpl-enchilada-firstboot`.
- For a dev image of the same commit: `make image-oneplus6-firstboot && make
  check-oneplus6` (a local build: the owner's OK first).

### Host

- Tools: `sudo apt install fastboot adb` (approved for the dev host, session 12).
  Check: `fastboot --version`, `adb version`. Ubuntu 22.04 ships version 10.0.0 (old,
  but has everything below; **unverified** with this phone).
- Fallback if that fastboot is too old (unknown command or option, a hang while sending,
  errors flashing `userdata`): Google's current **platform-tools** (fastboot + adb,
  prebuilt). Not installed; it's a download from outside Debian/Ubuntu, so ask the
  owner first. Unpack outside the repo and call the binaries by path, without changing
  the system's:

  ```sh
  mkdir -p ~/opt && cd ~/opt
  wget https://dl.google.com/android/repository/platform-tools-latest-linux.zip
  unzip platform-tools-latest-linux.zip            # -> ~/opt/platform-tools/
  ~/opt/platform-tools/fastboot --version
  ```
  Then use `~/opt/platform-tools/fastboot` in place of `fastboot` in the steps below.
  The udev rules from Ubuntu's `android-sdk-platform-tools-common` still apply.
  Release notes: <https://developer.android.com/tools/releases/platform-tools>.
- USB permissions: Ubuntu's `android-sdk-platform-tools-common` (pulled in by adb /
  fastboot) installs udev rules for Android devices; you may have to be in group
  `plugdev`. If `fastboot devices` prints nothing, try once with `sudo` to tell a
  permission problem from a cable problem. **unverified**
- A good USB-C cable (data, not charge-only).
- Where backups go: **outside the repo and never in git**, e.g.
  `~/lpl-backups/oneplus6-<serial>/`, plus a second copy offline (USB stick). They contain
  the IMEI: treat them as private, don't upload them anywhere.

## 1. Prepare Android (before unlocking)

1. Update OxygenOS to the latest version it offers and install every update. Mobian:
   "Mobian uses FW files from Android partitions for enabling various peripherals (e.g.
   WIFI)" — `droid-juicer` copies them on first boot from the firmware partitions of the
   active slot. Installing the last OTA a second time (so both slots carry the same
   firmware) is often recommended for A/B phones. **unverified** whether it matters here.
2. Note the active slot after updating (step 2 shows it in fastboot). Mobian's known-good
   reports are for slot `a`.
3. Settings → About phone → tap *Build number* 7× → Developer options: enable **OEM
   unlocking** and **USB debugging**. **unverified** (menu names may differ by OxygenOS version)

## 2. Unlock the bootloader (wipes the phone)

```sh
adb devices                      # accept the RSA prompt on the phone
adb reboot bootloader            # or: power off, then hold Power + Volume up
fastboot devices                 # shows the serial
fastboot getvar current-slot
fastboot oem unlock              # confirm on the phone with the volume keys + power
```

- Fastboot mode by keys (Mobian wiki): with the phone off, hold **Power + Volume up**
  until the screen shows a green **START**.
- `fastboot oem unlock` is the OnePlus 6 command; newer phones use `fastboot flashing
  unlock`. **unverified** — the pmOS wiki has an unlock section for this phone
  (hardware facts only; don't post in their channels, AI policy).
- After unlocking, the phone wipes itself and boots Android again (an "unlocked" warning
  at every boot is normal). Re-enable USB debugging if you want adb in Android.

## 3. Back up the unique partitions — before anything else

Boot a temporary recovery into RAM (nothing is flashed), copy the partitions out with
`dd` over adb, check them.

1. Download the official TWRP for enchilada from https://dl.twrp.me/enchilada/ — the
   latest listed (2026-11-24) is `twrp-3.7.0_11-0-enchilada.img`. Check its signature /
   checksum from the same page.
2. Boot it without flashing:

   ```sh
   adb reboot bootloader
   fastboot boot twrp-3.7.0_11-0-enchilada.img
   adb devices                    # "recovery" once TWRP is up; cancel any decrypt prompt
   ```
   **unverified** details (TWRP may ask for a PIN to decrypt /data — not needed for raw
   partitions). Backup done and verified on 2026-11-27 (110 ok).
3. List the partitions and save the table:

   ```sh
   B=~/lpl-backups/oneplus6-$(adb get-serialno); mkdir -p "$B" && cd "$B"
   adb shell 'ls -l /dev/block/bootdevice/by-name/' > partitions.txt
   adb shell 'cat /proc/partitions' > proc-partitions.txt
   ```
4. Copy them. **Must have** (names checked against TWRP's and LineageOS' enchilada trees
   and rmtfs, not on the phone — check `partitions.txt`; names may carry `_a`/`_b`):

   | Partition(s) | Why |
   |---|---|
   | `modemst1`, `modemst2`, `fsg`, `fsc` | modem EFS: IMEI, radio NV data (TWRP backs them up as "EFS"). rmtfs serves these to the modem DSP on Linux. |
   | `oem_stanvbk*`, `oem_dycnvbk*` | OnePlus NV backups (static / dynamic) — rmtfs maps them too. Possibly slotted (`_a`/`_b`). |
   | `persist` | sensor + Wi-Fi/BT calibration, per-device keys (mounted at `/mnt/vendor/persist` by LineageOS) |
   | `op2`, `param` | OnePlus device data / settings (`op2` mounted by LineageOS; `param` handled by OnePlus' own tools) |
   | `modem_a/_b`, `dsp_a/_b`, `bluetooth_a/_b` | firmware that `droid-juicer` reads (not unique, but this exact version works with this phone) |
   | `dtbo_a/_b`, `boot_a/_b` | stock images; step 5 erases `dtbo` and replaces `boot` |

   Simplest and safest: copy **every** partition except the large ones you can get back
   from an OxygenOS image (`system_*`, `vendor_*`, `userdata`):

   ```sh
   for p in $(adb shell 'ls /dev/block/bootdevice/by-name/' | tr -d '\r'); do
     case $p in system_*|vendor_*|userdata) continue ;; esac
     echo "== $p"
     adb exec-out "dd if=/dev/block/bootdevice/by-name/$p 2>/dev/null" > "$p.img"
   done
   ```
   `adb exec-out` is binary-safe (`adb shell` mangles bytes). **unverified** — total size
   expected well under 2 GB.
5. Verify: compare checksums on both sides, check none is empty.

   ```sh
   for f in *.img; do p=${f%.img}
     a=$(adb shell "sha256sum /dev/block/bootdevice/by-name/$p" | cut -d' ' -f1)
     b=$(sha256sum "$f" | cut -d' ' -f1)
     [ "$a" = "$b" ] && echo "ok   $p" || echo "DIFF $p"
   done
   ls -lS                         # no 0-byte files
   ```
6. Copy the folder to a second, offline place. `fastboot reboot bootloader`.

Restoring one later (e.g. `persist`): from TWRP, `adb push persist.img /tmp/` then
`adb shell dd if=/tmp/persist.img of=/dev/block/bootdevice/by-name/persist`.
**unverified**; double-check the target name before any `dd` to a block device.

## 4. Test boot without flashing — shows nothing on this phone

`fastboot boot` of a Linux boot image leaves the OnePlus logo on the screen, for Mobian's
image and for ours (2026-11-28), so it tests nothing here: **skip to step 5.** It still
starts TWRP (step 3, [evidence](#if-it-fails-evidence)). It loads the image into RAM and
runs it once; the partitions stay as they are, and the next power cycle (hold Power
~10 s) boots whatever is flashed.

## 5. Flash

A/B slots: `boot` and `dtbo` exist per slot (`boot_a`/`boot_b`); fastboot writes the
active slot when no slot is given. `userdata` is shared. Plan: put lpl on the active
slot (Mobian tested `a`), leave the other slot's stock `boot`/`dtbo` alone as a way back
(the step 3 backup has both slots anyway).

0. **Into fastboot** (the phone shows a green **START**; `fastboot devices` lists it):
   - from Android: `adb reboot bootloader`, or with the phone off hold **Power + Volume
     up** (step 2);
   - from a running Linux Pocket Lab with root's key from the laptop (after a release
     flash, [step 4](#after-a-release-flash)): `ssh root@10.66.0.1 systemctl reboot
     --reboot-argument=bootloader` (about 10 s; `systemctl reboot bootloader` is refused,
     "Too many arguments"). Without that key: on the phone `sudo systemctl reboot
     --reboot-argument=bootloader` (admin password), or power off and the keys.
   Before reflashing a phone that runs it: [save what is on it](#before-a-reflash-save-what-is-on-the-phone).
1. Pick the slot (optional; Mobian: "before any other fastboot command"):

   ```sh
   fastboot getvar current-slot
   fastboot --set-active=a
   ```
2. Flash root filesystem and boot image, then reboot (Mobian's order). `N` is the image
   name without its ending: a release from [step 0](#0-download-and-check-a-release)
   (`N=$D/lpl-enchilada-release`), or a local dev build
   (`N=out/oneplus6/lpl-enchilada-firstboot`):

   ```sh
   fastboot flash boot $N.boot.img
   fastboot erase userdata                       # Mobian: optional, helps after another distro
   fastboot -S 100M flash userdata $N.rootfs.img
   fastboot erase dtbo
   fastboot reboot                               # only if nothing above said error: or FAILED
   ```
   - Messages that are fine: `Did you mean to fastboot format this ext4 partition?` (at
     `erase userdata`), `Invalid sparse file format at header magic` (below), and 17-19
     `Sending sparse 'userdata' n/N … OKAY` chunks (about 2 min). `erase dtbo` printed a
     total time of 95 s once (2026-12-07) though the erase itself took 0.01 s.
   - `-S 100M`: send the image in 100 MB sparse chunks (Mobian). Our rootfs is a raw ext4
     image (Mobian's is already sparse); fastboot converts it on the fly and prints
     `Invalid sparse file format at header magic` for any raw image. The file size must be
     a multiple of 4096, or the flash fails with `don't care size … is not a multiple of
     the block size` and `Bad Buffer Size` (2026-11-28; the build cuts the image to size
     and `make check-oneplus6` checks it). **Read the output: any `error:` or `FAILED`
     means `userdata` is not usable; don't reboot into it.**
   - If fastboot still refuses the raw image, convert it to Android's sparse format first
     and flash that instead. The tool is `img2simg`, from the Ubuntu/Debian package
     `android-sdk-libsparse-utils` (not installed; ask first):

     ```sh
     sudo apt install android-sdk-libsparse-utils
     img2simg out/oneplus6/lpl-enchilada-firstboot.rootfs.img \
              out/oneplus6/lpl-enchilada-firstboot.rootfs.simg
     fastboot -S 100M flash userdata out/oneplus6/lpl-enchilada-firstboot.rootfs.simg
     ```
     If the problem is fastboot itself (old version), try the platform-tools fastboot
     from step 0 (Host) first. **unverified**
   - Mobian: if the phone hangs after a fastboot command succeeded, power it off, enter
     fastboot again and run the remaining commands; end with `fastboot reboot`.
   - **Why not `fastboot boot` for the first full boot:** on the first boot
     `droid-juicer` copies firmware from the Android partitions, then runs
     `zz-qcom-bootimg`, which **rebuilds the boot image from the one flashed in the
     active `boot` slot and writes it back**, and then **reboots**. With stock Android
     still in `boot`, that would write a mix of Android's image and our kernel into
     `boot_a` and reboot into it. With our image flashed, it just adds the firmware to
     the initrd (read from droid-juicer's package, 2026-11-24; **unverified** on the phone).
3. Expect **two boots**: the first one extracts firmware and reboots by itself
   (`droid-juicer`), and grows the filesystem to the size of userdata (about a minute
   in all on 2026-12-07). Then: a **release image** →
   [after a release flash](#after-a-release-flash) (no SSH until you add a key on the
   phone); a **dev image** → the passwords below and
   [first-boot-checklist.md](first-boot-checklist.md) (USB SSH first).

Later kernel updates on the phone: `qcom-phone-utils`' hook
(`/etc/kernel/postinst.d/zz-qcom-bootimg`) rebuilds the boot image from the running one
and writes it to the active `boot` slot (`qbootctl`). **unverified**

The locked image (`lpl-enchilada.*`, `lock_on_start=yes`) is flashed the same way once
the first-boot checks pass. Its rootfs replaces the whole userdata again (everything on
the phone is lost); for one setting, editing `/etc/lpl/device.conf` over SSH is enough.

**After a reflash the SSH host key is new** (the phone makes its keys on the first boot,
ADR 0019): on the laptop `ssh-keygen -R 10.66.0.1` (and the Wi-Fi address if you used
it). It stays the same across reboots.

**Then, once per flash of a dev image** (own builds from ADR 0020 on; a release image
asks for both at its first start instead), typed on the laptop:

```sh
ssh -t root@10.66.0.1 passwd          # root's password: what sudo asks for on the phone
ssh -t root@10.66.0.1 passwd phone    # a new lock screen PIN instead of 1234 (digits)
```
Root has no password in the image, and `sudo` as `phone` doesn't work until it has one.
Root commands from the laptop work from the start (`ssh root@10.66.0.1`, the build key).

## 6. Back to stock Android

From least to most drastic; all **unverified** on our phone.

1. **Other slot:** if the other slot still has stock `boot` + `dtbo`:
   `fastboot --set-active=b` (the other one), `fastboot -w` (wipes userdata — our
   rootfs — so Android can make a fresh one), `fastboot reboot`.
2. **Restore from the backup** (step 3): `fastboot flash boot_a boot_a.img`,
   `fastboot flash dtbo_a dtbo_a.img`, `fastboot -w`, `fastboot reboot`.
3. **EDL "unbrick" (MSM Download Tool, Windows only):** Mobian's page links full
   recovery packages for OxygenOS 10.3.8:
   https://archive.org/details/one-plus-6-oxygen-os-10.3.8 — rewrites every partition
   from the package, **wipes the phone and relocks the bootloader**. Works even when
   fastboot doesn't come up (EDL mode: phone off, hold Volume up + Volume down, plug in
   USB — **unverified**). Then update OxygenOS again. It does **not** restore your own `modemst*` /
   `persist` if they were damaged — restore those from step 3 (unlock first).
4. Lock the bootloader again only on full stock (`fastboot oem lock`, wipes again).
