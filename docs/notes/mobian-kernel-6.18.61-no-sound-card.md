# Mobian bug report (b): no sound card after some boots, 6.18.61-1 on OnePlus 6

Status: **ready to paste, not filed** (the owner files it). Device line from the owner
(2026-11-30). No serial numbers or MAC addresses below.
Where to file: Mobian's sdm845 kernel tracker on salsa.debian.org
(`Mobian-team/devices/kernels/sdm845-linux`, Issues).
The other, separate issue: [UFS errors with 6.12.117-1](mobian-kernel-6.12.117-storage-errors.md).
Not tried: a plain Mobian image. Our workaround: `adsp-link.sh` in the OnePlus 6 overlay.

---

**Title:** linux-image-6.18-sdm845 6.18.61-1, OnePlus 6: ADSP sometimes up without QRTR services, so no sound card; reconnecting its channel fixes it

**Body** (everything below this line):

---

**Device:** OnePlus 6 (enchilada), A6003, firmware from OxygenOS 11.1.2.2 (last official),
bootloader unlocked, slot a, dtbo erased.

**Kernel:** linux-image-6.18-sdm845 6.18.61-1 from repo.mobian.org trixie-updates
(`#6.18.61-1 SMP PREEMPT Tue Nov 24 21:40:06 UTC 2026`).
**Userspace:** Debian trixie with Mobian's `qcom-support-common` and `droid-juicer`
firmware; Debian's `protection-domain-mapper` 1.0-7 (userspace `pd-mapper`;
`qcom_pd_mapper` is not loaded).

**How often:** about 1 in 10 boots (3 of 29, 2026-11-29/30; both reboots and power-ons).
We have only a few boot logs with 6.12.90-1 on this phone; none shows it.

**Symptom:** `/proc/asound/cards` says "no soundcards". No `Adding APR/GPR dev` lines, no
`SLIM controller Registered`, no WCD934x chip id. A failed boot:

    [   15.987699] remoteproc remoteproc0: remote processor adsp is now up
    [   16.997382] qcom,slim-ngd-ctrl 171c0000.slim-ngd: QMI wait timeout
    [   27.624367] platform sound: deferred probe pending: msm-snd-sdm845: MultiMedia1: error getting cpu dai name

A good boot, for comparison:

    [   15.907870] remoteproc remoteproc1: remote processor adsp is now up
    [   16.083224] qcom,slim-ngd-ctrl 171c0000.slim-ngd: SLIM controller Registered
    [   16.165570] wcd934x-slim 217:250:1:0: WCD934x chip id major 0x108, minor 0x1
    [   17.277135] qcom,apr remoteproc-adsp:glink-edge.apr_audio_svc.-1.-1: Adding APR/GPR dev: aprsvc:service:4:3
    [   18.341533] qcom,slim-ngd-ctrl 171c0000.slim-ngd: QMI wait timeout        (also on good boots)

No `PDR:` errors, no failed units; `remoteproc` says the ADSP is `running`.

**What is missing** (looked at on one failed boot): the ADSP's rpmsg channel is there and
bound (`remoteproc-adsp:glink-edge.IPCRTR.-1.-1` -> `qcom_smd_qrtr`), but `qrtr-lookup`
shows **no service at all on the ADSP's node (5)**. The modem's and the SLPI's services
are present. A good boot has these on node 5:

      Service Version Instance Node  Port
           15       1       32    5     1  Test service
           66       1       74    5     2  Service registry notification service
           43       2       20    5     5  Subsystem control service
           51       1        5    5     6  CoreSight remote tracing service
           24       1        1    5     8  Thermal mitigation device service
           15       1       33    5     9  Test service
          769       1        0    5    11  SLIMbus control service

So `slim-ngd` never sees service 769 and the APR / PDR users never see the notifier (66);
they wait for ever.

**What fixes it:** reconnecting the channel. After the unbind it is re-created and bound
again by itself, and at once all seven services, the APR devices, the codec and the sound
card appear, without errors:

    echo remoteproc-adsp:glink-edge.IPCRTR.-1.-1 > /sys/bus/rpmsg/drivers/qcom_smd_qrtr/unbind

Restarting `pd-mapper` does not help (tried on another failed boot). Stopping and starting
the ADSP remoteproc also brings a card (tried on a good boot only; `slim-ngd` logs many
"unable to prepare channel" errors while it goes down).

We now run a boot service that does the unbind if service 769 is not listed about 20 s
after it starts. We have not yet seen it meet a failed boot by itself.

**Cause: unknown.** Traced on good boots only (kprobes, glink trace events): the ADSP
opens the channel, the kernel answers, `qcom_smd_qrtr_probe` takes 3-24 us, intents are
exchanged, the ADSP's first packet arrives 0.5-1.1 ms after the probe and the name service
answers its HELLO. We first suspected `qcom_smd_qrtr_callback` returning -EAGAIN for a
packet arriving before `dev_set_drvdata()`, but the ADSP gets receive intents only after
the probe, so that looks unlikely. No failed boot happened while tracing, so we don't know
where the handshake stops there.

**Context:** we build a Debian trixie based image with Mobian's sdm845 device packages
(light-phone-linux). Happy to test patches or add traces.
