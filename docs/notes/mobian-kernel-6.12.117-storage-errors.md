# Mobian bug report (a): UFS storage errors with 6.12.117-1 on OnePlus 6

Status: **ready to paste, not filed** (the owner files it). Device line from the owner
(2026-11-30). No serial numbers or MAC addresses below.
Where to file: Mobian's sdm845 kernel tracker on salsa.debian.org
(`Mobian-team/devices/kernels/sdm845-linux`, Issues).
The other, separate issue: [no sound card with 6.18.61-1](mobian-kernel-6.18.61-no-sound-card.md).

Background, not part of the report.

**Newer kernels on repo.mobian.org** (arm64 indexes read 2026-11-29; each index matched
the hash in its `InRelease`, whose signature was not checked):

| Suite (`InRelease` date) | `linux-image-*-sdm845` |
|---|---|
| `trixie` (2026-05-23) | 6.12.90-1 |
| `trixie-updates` (2026-11-25) | 6.12.117-1, **6.18.61-1** |
| `forky` (2026-11-17) | 6.12.90-1 (same file as `trixie`), **6.18.32-1** |
| `staging` (2026-11-28) | 6.12.117-1, 6.18.61-1, 7.2.15-1, 7.3.6-1 |

So `forky` has **no newer 6.12**, but it and `trixie-updates` offer a 6.18 kernel (its own
package name, `linux-image-6.18-sdm845`).

---

**Title:** linux-image-6.12-sdm845 6.12.117-1: constant UFS errors on OnePlus 6 (enchilada); 6.18.61-1 is clean

**Body** (everything below this line):

---

**Device:** OnePlus 6 (enchilada), A6003, firmware from OxygenOS 11.1.2.2 (last official),
bootloader unlocked, slot a, dtbo erased.
UFS part: `SAMSUNG KLUDG4U1EA-B0C1 rev 0500`.

**Kernel:** linux-image-6.12-sdm845 6.12.117-1 from repo.mobian.org trixie-updates
(`#6.12.117-1 SMP PREEMPT Sun Nov 15 16:03:10 UTC 2026`, gcc 16.2.0).

**6.18.61-1 is clean:** `linux-image-6.18-sdm845` 6.18.61-1 (trixie-updates) on the same
phone showed none of these errors, and no I/O or ext4 errors, in the kernel logs of 30
boots over two days (2026-11-29/30), including a short load test (2 GiB written and read
back, 20 GiB read).

**6.12.90-1 works too** (Mobian trixie, same file in forky; `May 17 2026` build, gcc 15) on
the same phone: no UFS errors in the logs we saved from our images with it (before and
after this test), nor in the dmesg saved from Mobian's 2026-11-22 weekly sdm845 image,
which runs it. Our 6.12.117 test image came from the same recipe as the 6.12.90 one; the
differences were the kernel pin and one systemd drop-in for droid-juicer.

**What happens with 6.12.117-1:** the system boots, and the UFS controller reports errors
from about **5.7 s** of kernel time. Driver's error history in the first dump of the first
boot (timestamps are the driver's own; the register dumps are left out):

    ufshcd-qcom 1d84000.ufshc: ufshcd_err_handler started; HBA state eh_non_fatal; powered 1; shutting down 0; saved_err = 4; saved_uic_err = 64; force_reset = 0
    ufshcd-qcom 1d84000.ufshc: ufshcd_check_errors: saved_err 0x4 saved_uic_err 0x42
    ufshcd-qcom 1d84000.ufshc: saved_err=0x4, saved_uic_err=0x42
    ufshcd-qcom 1d84000.ufshc: last intr at 5780920 us, last intr status=0x1
    ufshcd-qcom 1d84000.ufshc: pa_err[0] = 0x80000010 at 5772807 us
    ufshcd-qcom 1d84000.ufshc: pa_err[1] = 0x80000010 at 5777769 us
    ufshcd-qcom 1d84000.ufshc: dl_err[0] = 0x80000008 at 5709385 us
    ufshcd-qcom 1d84000.ufshc: dl_err[1] = 0x80000001 at 5780400 us
    ufshcd-qcom 1d84000.ufshc: dev_reset[0] = 0x0 at 4054063 us

They keep coming every few seconds. From `dmesg` about four minutes into the second boot:

    [  228.411972] ufshcd-qcom 1d84000.ufshc: ufshcd_err_handler started; HBA state eh_non_fatal; powered 1; shutting down 0; saved_err = 4; saved_uic_err = 64; force_reset = 0
    [  228.417813] ufshcd-qcom 1d84000.ufshc: ufshcd_check_errors: saved_err 0x4 saved_uic_err 0x42
    [  229.998162] ufshcd-qcom 1d84000.ufshc: ufshcd_err_handler finished; HBA state operational
    [  230.747939] ufshcd-qcom 1d84000.ufshc: ufshcd_err_handler started; HBA state eh_non_fatal; powered 1; shutting down 0; saved_err = 4; saved_uic_err = 64; force_reset = 0
    [  230.755491] ufshcd-qcom 1d84000.ufshc: ufshcd_check_errors: saved_err 0x4 saved_uic_err 0x42
    [  232.339391] ufshcd-qcom 1d84000.ufshc: ufshcd_err_handler finished; HBA state operational
    [  234.694595] ufshcd-qcom 1d84000.ufshc: ufshcd_err_handler started; HBA state eh_non_fatal; powered 1; shutting down 0; saved_err = 4; saved_uic_err = 64; force_reset = 0
    [  234.730091] ufshcd-qcom 1d84000.ufshc: ufshcd_check_errors: saved_err 0x4 saved_uic_err 0x42

Totals in the driver's last dump (about 255 s): `pa_err` 174, `dl_err` 94, `dev_reset` 46,
`host_reset` 45; no record of `fatal_err` or `task_abort`.

**What followed:** each error was handled by a device and host reset, and the controller
returned to "operational". The system reached its login session with no failed units, and
a first-boot job that rewrites the boot partition and reboots completed. In the saved logs
(first boot about 45 s, second about 4 minutes 15 s) there are **no I/O errors, no ext4
errors, no read-only remount, no hang and no crash**. We did not run it longer or stress
the storage on this kernel.

**Reproduce:** boot 6.12.117-1 on enchilada, wait ~15 s, `dmesg | grep -i ufshcd`.
Going back to 6.12.90-1 (a fresh flash) made the errors go away; we now use 6.18.61-1.

**Context:** we build a Debian trixie based image with Mobian's sdm845 device packages
(light-phone-linux). Happy to test patches or newer builds.
