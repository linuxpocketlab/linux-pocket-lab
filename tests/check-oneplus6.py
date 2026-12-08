#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Check the OnePlus 6 build artifacts without a phone (make check-oneplus6):
#   check-oneplus6.py DIR     checks every DIR/<name>.boot.img + <name>.rootfs.img pair
# boot.img: Android header v0 (magic, page size, load addresses as in Mobian's image),
# kernel = gzip'd arm64 Image + one appended DTB for enchilada (the IDs the bootloader
# selects it by), initrd with the display drivers, cmdline. rootfs.img: ext4 whose UUID is
# the cmdline's mobile.root, and (via debugfs, e2fsprogs) the same kernel modules, DTB
# and initrd as the boot image, device settings, SSH key, apt pins, USB networking, the
# firewall and mobile data files (compared with this checkout's).
# <name>-release (ADR 0022): no SSH key, no password, first-start marker, empty machine-id.
# Python stdlib + debugfs only (+ zstd if the initrd uses it). Exit status 1 on failure.
import glob
import os
import re
import shutil
import struct
import subprocess
import sys
import time
import zlib

failures = 0

# Reference: Mobian's weekly boot-enchilada.img of 2026-11-22 (header and DTB compared
# 2026-11-27: same header values, byte-identical DTB with kernel 6.12.90).
HEADER = {"kernel_addr": 0x10008000, "ramdisk_addr": 0x11000000, "second_size": 0,
          "second_addr": 0, "tags_addr": 0x10000100, "page_size": 4096,
          "header_version": 0}
# DTB root properties (32-bit cells): SoC id/revision and OnePlus' board id; the 6T
# (fajita) has others. The bootloader picks the appended DTB by them.
DTB_IDS = {"qcom,msm-id": (0x141, 0x20001), "qcom,board-id": (0x8, 0x0, 0x459B, 0x16)}
# Pinned Mobian packages (ADR 0013): {package: (version, SHA-256 of the .deb)} from the
# device recipe's list of our copies; the pins in the overlay must match it.
PINNED_LIST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "image", "devices",
                           "oneplus-enchilada", "pinned-packages.txt")
PINNED = {}
for _line in open(PINNED_LIST, encoding="utf-8"):
    _f = _line.split()
    if len(_f) == 3 and not _f[0].startswith("#") and _f[2].endswith(".deb"):
        PINNED[_f[2].split("_")[0]] = (_f[2].split("_")[1].replace("%3a", ":"), _f[1])
# The kernel (owner 2026-11-30: 6.18; 6.18.65-1 since 2026-12-05): Mobian's trixie-updates
# build, moved only after a test flash.
KERNEL_PKG = "linux-image-6.18-sdm845"
KERNEL = PINNED[KERNEL_PKG][0]
# Needed in the initrd for a picture before the root filesystem is mounted.
INITRD_MODULES = ("msm", "panel-samsung-sofef00", "dispcc-sdm845")
# Storage and root filesystem: built into the kernel, or the initrd needs the module
# (6.12-sdm845 has them built in, 6.18-sdm845 as modules).
ROOT_MODULES = ("ufshcd-core", "ufshcd-pltfrm", "ufs-qcom", "phy-qcom-qmp-ufs", "ext4")
INITRD_FILES = ("usr/bin/busybox", "scripts/init-premount/mobile-root",
                "scripts/local-bottom/mobile-root")
# The explicit device package list (ADR 0013 phase 1, session 45; the recipe has a reason
# for each, docs/notes/oneplus6-package-list.md) and what it replaced: Mobian's
# metapackage, what only it pulled in, NetworkManager.
DEVICE_PACKAGES = ("busybox", "linux-image-6.18-sdm845", "qcom-phone-utils", "mkbootimg",
                   "qbootctl", "droid-juicer", "firmware-qcom-soc", "firmware-atheros",
                   "rmtfs", "tqftpserv", "protection-domain-mapper", "qrtr-tools",
                   "libqmi-utils", "bluez", "systemd-zram-generator")
DROPPED = ("sdm845-support", "qcom-support-common", "mobian-tweaks-common",
           "mobile-tweaks-common", "mobile-usb-networking", "network-manager", "libnm0",
           "wpasupplicant", "make-dynpart-mappings", "libdrm-freedreno1")
# netconsole: dev images only (OnePlus 6 builds without release=yes), never in a release
NETCONSOLE_FILES = ("/usr/share/lpl/netconsole.sh", "/etc/systemd/system/lpl-netconsole.service",
                    "/etc/udev/rules.d/90-lpl-netconsole.rules")


def check(ok, what, detail=""):
    global failures
    print(f"  {'ok  ' if ok else 'FAIL'} {what}" + (f" — {detail}" if detail else ""))
    if not ok:
        failures += 1
    return ok


def parse_fdt(blob):
    """Root node properties (raw bytes) of a flattened device tree; None if not an FDT."""
    if len(blob) < 40 or struct.unpack(">I", blob[:4])[0] != 0xD00DFEED:
        return None
    total, off_struct, off_strings = struct.unpack(">III", blob[4:16])
    props, depth, pos = {}, 0, off_struct
    while pos < total:
        (tok,) = struct.unpack(">I", blob[pos:pos + 4])
        pos += 4
        if tok == 1:                                   # FDT_BEGIN_NODE
            end = blob.index(b"\0", pos)
            pos = (end + 4) & ~3
            depth += 1
        elif tok == 2:                                 # FDT_END_NODE
            depth -= 1
        elif tok == 3:                                 # FDT_PROP
            ln, nameoff = struct.unpack(">II", blob[pos:pos + 8])
            val = blob[pos + 8:pos + 8 + ln]
            pos = (pos + 8 + ln + 3) & ~3
            if depth == 1:
                name = blob[off_strings + nameoff:blob.index(b"\0", off_strings + nameoff)]
                props[name.decode()] = val
        elif tok == 4:                                 # FDT_NOP
            continue
        elif tok == 9:                                 # FDT_END
            break
        else:
            return None
    props["_totalsize"] = total
    return props


def fdt_node(blob, prefix):
    """(name, {property: raw bytes}) of the first node whose name starts with prefix."""
    off_struct, off_strings = struct.unpack(">II", blob[8:16])
    pos, cur, found = off_struct, None, None
    while pos < len(blob):
        (tok,) = struct.unpack(">I", blob[pos:pos + 4])
        pos += 4
        if tok == 1:
            end = blob.index(b"\0", pos)
            name = blob[pos:end].decode()
            pos = (end + 4) & ~3
            if found is None and name.startswith(prefix):
                found = (name, {})
                cur = found[1]
            else:
                cur = None
        elif tok == 2:
            if cur is not None:
                return found
        elif tok == 3:
            ln, nameoff = struct.unpack(">II", blob[pos:pos + 8])
            if cur is not None:
                pname = blob[off_strings + nameoff:blob.index(b"\0", off_strings + nameoff)]
                cur[pname.decode()] = blob[pos + 8:pos + 8 + ln]
            pos = (pos + 8 + ln + 3) & ~3
        elif tok == 9:
            break
    return found


def fdt_str(fdt, name):
    return fdt.get(name, b"").rstrip(b"\0").replace(b"\0", b" ").decode(errors="replace")


def fdt_cells(fdt, name):
    val = fdt.get(name, b"")
    return struct.unpack(f">{len(val) // 4}I", val[:len(val) // 4 * 4])


def cpio_names(data):
    """File names in an initrd: newc cpio archives, plain, gzip or zstd, concatenated."""
    names, pos = set(), 0
    while pos < len(data):
        if data.startswith(b"070701", pos):
            while data.startswith(b"070701", pos):
                size = int(data[pos + 54:pos + 62], 16)
                nlen = int(data[pos + 94:pos + 102], 16)
                name = data[pos + 110:pos + 110 + nlen - 1].decode(errors="replace")
                pos += (110 + nlen + 3) & ~3
                pos += (size + 3) & ~3
                if name == "TRAILER!!!":
                    break
                names.add(name.removeprefix("./"))
        elif data.startswith(b"\x1f\x8b", pos):
            d = zlib.decompressobj(16 + zlib.MAX_WBITS)
            names |= cpio_names(d.decompress(data[pos:]))
            pos = len(data) - len(d.unused_data)
        elif data.startswith(b"\x28\xb5\x2f\xfd", pos) and shutil.which("zstd"):
            r = subprocess.run(["zstd", "-dcq"], input=data[pos:], capture_output=True)
            names |= cpio_names(r.stdout)
            break
        elif data[pos] == 0:                           # padding between archives
            pos += 1
        else:
            break
    return names


def fmt_uuid(b):
    h = b.hex()
    return f"{h[:8]}-{h[8:12]}-{h[12:16]}-{h[16:20]}-{h[20:]}"


def ramdisk_format(data):
    for magic, name in ((b"\x1f\x8b", "gzip"), (b"\x28\xb5\x2f\xfd", "zstd"),
                        (b"\xfd7zXZ\0", "xz"), (b"\x02\x21\x4c\x18", "lz4"),
                        (b"070701", "cpio (uncompressed head)")):
        if data.startswith(magic):
            return name
    return None


def debugfs(img, cmd):
    r = subprocess.run(["debugfs", "-R", cmd, img], capture_output=True)
    return r.stdout


def exists(img, path):
    return b"Inode:" in debugfs(img, f"stat {path}")


def check_boot(path, firstboot):
    print(f"{os.path.basename(path)} ({os.path.getsize(path) / 2**20:.1f} MiB)")
    data = open(path, "rb").read()
    info = {}
    if not check(data[:8] == b"ANDROID!", "Android boot image magic"):
        return info
    (ksize, kaddr, rsize, raddr, ssize, saddr, taddr, page, hver, _osver) = \
        struct.unpack("<10I", data[8:48])
    cmdline = (data[64:576].split(b"\0")[0] + data[608:1632].split(b"\0")[0]).decode()
    info["cmdline"] = cmdline
    print(f"     header v{hver}, page {page}, kernel {ksize} B @ {kaddr:#x}, ramdisk {rsize} B @ "
          f"{raddr:#x}, second {ssize} B @ {saddr:#x}, tags @ {taddr:#x}")
    # mkbootimg's default base 0x10000000 + Mobian's offsets (second_addr is 0 without
    # a second stage)
    got = {"kernel_addr": kaddr, "ramdisk_addr": raddr, "second_size": ssize,
           "second_addr": saddr, "tags_addr": taddr, "page_size": page,
           "header_version": hver}
    for field, want in HEADER.items():
        check(got[field] == want, f"header {field} = {want:#x} (as Mobian)", f"{got[field]:#x}")

    def pages(n):
        return (n + page - 1) // page * page
    kernel = data[page:page + ksize]
    ramdisk = data[page + pages(ksize):page + pages(ksize) + rsize]
    info["ramdisk"] = ramdisk

    d = zlib.decompressobj(16 + zlib.MAX_WBITS)
    try:
        image = d.decompress(kernel)
    except zlib.error as e:
        check(False, "kernel is gzip (Image.gz + DTB)", str(e))
        return info
    dtb = d.unused_data
    check(d.eof, "kernel is gzip (Image.gz + DTB)", f"Image {len(image) / 2**20:.1f} MiB")
    check(image[0x38:0x3C] == b"ARM\x64", "arm64 Image header magic")
    m = re.search(rb"Linux version (\S+) \(.*?\) (#\S+)", image)
    if check(m is not None, "kernel version banner"):
        info["kver"] = m.group(1).decode()
        build = m.group(2).decode()
        print(f"     kernel {info['kver']} {build}")
        check(build == f"#{KERNEL}", f"kernel in boot.img is the pinned {KERNEL}", build)
    fdt = parse_fdt(dtb)
    if check(fdt is not None, "DTB appended to the kernel", f"{len(dtb)} B"):
        info["dtb"] = dtb[:fdt["_totalsize"]]
        check(fdt["_totalsize"] == len(dtb), "DTB fills the rest of the kernel section")
        compatible = fdt_str(fdt, "compatible")
        check("oneplus,enchilada" in compatible.split(),
              "DTB compatible has oneplus,enchilada", compatible)
        model = fdt_str(fdt, "model")
        check(model == "OnePlus 6", "DTB model = OnePlus 6", model)
        for prop, want in DTB_IDS.items():
            cells = fdt_cells(fdt, prop)
            check(cells == want, f"DTB {prop} = <{' '.join(map(hex, want))}>",
                  f"<{' '.join(map(hex, cells))}>")

        # pstore (TASKS, CrashDump): the kernel package's DTB already reserves a ramoops
        # region with a console record; we don't patch the DTB, this guards against a
        # kernel update that drops it
        node = fdt_node(info["dtb"], "ramoops@")
        if check(node is not None, "DTB: ramoops reserved-memory node (pstore)"):
            props = {k: fdt_cells(node[1], k) for k in node[1] if k != "compatible"}
            check(len(props.get("reg", ())) == 4 and props["reg"][3] >= 0x100000,
                  "DTB ramoops: region of 1 MiB or more", str(props.get("reg")))
            check(props.get("console-size", (0,))[0] >= 0x10000,
                  "DTB ramoops: console record (console-size)", str(props.get("console-size")))
        # the one property we add (dtb-quirks.py, ADR 0013 note): USB 2 LPM off, else the
        # USB network to a host with LPM drops after minutes
        node = fdt_node(info["dtb"], "usb@a600000")
        check(node is not None and "snps,usb2-gadget-lpm-disable" in node[1],
              "DTB: USB 2 LPM off for dwc3 (snps,usb2-gadget-lpm-disable)")

    fmt = ramdisk_format(ramdisk)
    check(rsize > 1_000_000 and fmt is not None, "initrd present",
          f"{rsize / 2**20:.1f} MiB, {fmt or 'unknown format'}")
    names = cpio_names(ramdisk)
    for mod in INITRD_MODULES:
        check(any(re.search(rf"/{mod}\.ko(\.\w+)?$", n) for n in names),
              f"initrd: module {mod} (display)")
    for f in INITRD_FILES:
        check(f in names, f"initrd: {f}")

    print(f"     cmdline: {cmdline}")
    args = cmdline.split()
    m = re.search(r"(?:^| )mobile\.root=UUID=([0-9a-f-]{36})(?: |$)", cmdline)
    if check(m is not None, "cmdline: mobile.root=UUID=…"):
        info["uuid"] = m.group(1)
    for a in ("mobile.qcomsoc=qcom/sdm845", "mobile.vendor=oneplus", "mobile.model=enchilada",
              "console=ttyMSM0,115200", "init=/sbin/init"):
        check(a in args, f"cmdline: {a}")
    check(not any(a.startswith("lpl.") for a in args),
          "cmdline: no lpl.* argument (scale is in device.conf)")
    return info


def check_release(path):
    """The release variant (ADR 0022, image/release.sh): nothing of the build machine,
    no password, the first start asks for the PIN."""
    for f in ("/root/.ssh/authorized_keys", "/home/phone/.ssh/authorized_keys"):
        check(not exists(path, f), f"release: no SSH key ({f})")
    shadow = dict(line.split(":", 2)[:2] for line in
                  debugfs(path, "cat /etc/shadow").decode().splitlines() if line.count(":") >= 2)
    check(shadow.get("phone", "")[:1] == "!", "release: phone has no password (no PIN 1234)")
    check(exists(path, "/var/lib/lpl/first-start") and exists(path, "/var/lib/lpl/first-start-admin"),
          "release: first-start markers (PIN, then admin password)")
    check(b"zoneinfo/Etc/UTC" in debugfs(path, "stat /etc/localtime"),
          "release: time zone Etc/UTC (not the build machine's)")
    check(b"/usr/share/lpl/first-start.py pin, /usr/share/lpl/first-start.py admin"
          in debugfs(path, "cat /etc/sudoers.d/50-lpl")
          and "Mode:  0755" in debugfs(path, "stat /usr/share/lpl/first-start.py").decode(),
          "release: first-start helper and its sudo rule")
    check(b"\nAuthorizedKeysFile /etc/ssh/authorized_keys/%u\n"
          in debugfs(path, "cat /etc/ssh/sshd_config.d/00-lpl-release.conf"),
          "release: SSH keys only from root's /etc/ssh/authorized_keys/ (phonectl ssh)")
    entries = [l for l in debugfs(path, "ls -p /etc/ssh/authorized_keys").decode().splitlines()
               if l.startswith("/") and l.split("/")[5] not in (".", "..")]
    check(not entries, "release: /etc/ssh/authorized_keys/ empty")


def check_first_boot_id(path):
    """Every image (image/first-boot-id.sh, ADR 0022)."""
    mid = debugfs(path, "stat /etc/machine-id").decode()
    check("Size: 0" in mid and not exists(path, "/var/lib/dbus/machine-id"),
          "machine-id empty (made on the first boot)")
    check(b'Fast link dest: "/dev/null"' in debugfs(path, "stat /etc/systemd/system/systemd-firstboot.service"),
          "systemd-firstboot masked (it would wait on the console)")
    check(b"\ndisable *\n" in debugfs(path, "cat /etc/systemd/system-preset/00-lpl.preset"),
          "no unit enabled by presets on the first boot")

    def mtime(f):
        m = re.search(r"^ *mtime: 0x([0-9a-f]+)", debugfs(path, f"stat {f}").decode(), re.M)
        return int(m.group(1), 16) if m else None
    epoch, preset = mtime("/usr/lib/clock-epoch"), mtime("/etc/systemd/system-preset/00-lpl.preset")
    check(epoch is not None and preset is not None and abs(epoch - preset) <= 120
          and "Size: 0" in debugfs(path, "stat /usr/lib/clock-epoch").decode(),
          "clock floor: /usr/lib/clock-epoch, empty, made at the build (first-boot-id.sh)",
          time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(epoch)) if epoch else "missing")


def check_firewall(path, kver, builtin):
    """ADR 0024: our rules, loaded at boot, and the kernel parts they need."""
    repo = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "image", "overlay")
    with open(os.path.join(repo, "etc", "nftables.conf"), "rb") as f:
        rules = f.read()
    got = debugfs(path, "cat /etc/nftables.conf")
    check(got == rules, "firewall: /etc/nftables.conf is the repo's (ADR 0024)",
          "missing" if not got else "" if got == rules else "differs from image/overlay")
    check(b"policy drop;" in got and exists(path, "/usr/sbin/nft")
          and exists(path, "/etc/systemd/system/sysinit.target.wants/nftables.service"),
          "firewall: nft installed, nftables.service enabled, input dropped by default")
    check("Mode:  0755" in debugfs(path, "stat /usr/share/lpl/firewall.py").decode()
          and b"ExecStartPost=-/usr/share/lpl/firewall.py record"
          in debugfs(path, "cat /etc/systemd/system/nftables.service.d/lpl.conf"),
          "firewall: firewall.py and the unit's drop-in (phonectl firewall status)")
    deps = debugfs(path, f"cat /usr/lib/modules/{kver}/modules.dep").decode()
    missing = [m for m in ("nf_tables", "nft_ct", "nft_limit", "nf_conntrack")
               if not re.search(rf"/{m}\.ko(\.\w+)?:", deps) and f"/{m}.ko\n" not in builtin]
    check(not missing, "firewall: kernel has nf_tables, nft_ct, nft_limit, nf_conntrack",
          "missing " + " ".join(missing) if missing else "")


def check_modem(path):
    """ADR 0023: ModemManager, polkit that grants nothing, the helper and its units."""
    overlays = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "image")
    shared = os.path.join(overlays, "overlay")
    device = os.path.join(overlays, "devices", "oneplus-enchilada", "overlay")
    names = {line.split("\t")[0] for line in
             debugfs(path, "cat /usr/share/lpl/image-packages.txt").decode().splitlines()}
    want = {"modemmanager", "polkitd", "libqmi-utils", "qcom-phone-utils", "rmtfs", "tqftpserv",
            "protection-domain-mapper", "qrtr-tools", "nftables"}
    extra = {"usb-modeswitch", "libmbim-utils", "pkexec"} & names
    check(want <= names and not extra, "modem: modemmanager + polkitd, QMI / QRTR helpers, "
          "nftables; no Recommends, no pkexec",
          " ".join([f"missing {n}" for n in sorted(want - names)] + [f"has {n}" for n in sorted(extra)]))
    files = {"etc/polkit-1/rules.d/00-lpl.rules": shared,
             "etc/dbus-1/system.d/lpl-modemmanager.conf": shared,
             "etc/systemd/resolved.conf.d/lpl.conf": shared,
             "etc/systemd/system/lpl-modem-enable.service": shared,
             "etc/systemd/system/lpl-mobile-data.service": shared,
             "etc/sudoers.d/50-lpl": shared,
             "usr/share/lpl/modem.py": shared,
             # SMS and SIM notices: the watcher (sway starts it), notifications that stay
             "usr/local/bin/phonectl": shared,
             "usr/share/lpl/quick.py": shared,
             "etc/lpl/sway/config": shared,
             "etc/lpl/mako/config": shared,
             "etc/systemd/system/qcom-modem-setup.service.d/lpl.conf": device,
             # Mobian's quick suspend/resume, ours since the trim (ADR 0013)
             "etc/systemd/system/ModemManager.service.d/lpl-quick-resume.conf": device}
    differ = []
    for name, root in files.items():
        with open(os.path.join(root, name), "rb") as f:
            if debugfs(path, f"cat /{name}") != f.read():
                differ.append(name)
    check(not differ, "modem: polkit rule, D-Bus policy, resolved, units, sudo rule, helper, "
          "phonectl, panel, sway and mako config, qcom-modem-setup and ModemManager drop-ins "
          "are the repo's",
          " ".join(differ))
    helper = "/usr/lib/polkit-1/polkit-agent-helper-1"
    mode = debugfs(path, f"stat {helper}").decode()
    overrides = debugfs(path, "cat /var/lib/dpkg/statoverride").decode().splitlines()
    check("Mode:  0755" in mode and f"root root 755 {helper}" in overrides,
          "modem: polkit-agent-helper-1 not setuid, kept so by dpkg-statoverride",
          " ".join(re.findall(r"Mode:\s+\d+", mode)))
    check("Mode:  0755" in debugfs(path, "stat /usr/share/lpl/modem.py").decode(),
          "modem: helper executable")
    wants = "/etc/systemd/system"
    check(exists(path, f"{wants}/multi-user.target.wants/ModemManager.service")
          and exists(path, f"{wants}/ModemManager.service.wants/lpl-modem-enable.service")
          and not any(exists(path, f"{wants}/{t}.wants/lpl-mobile-data.service")
                      for t in ("multi-user.target", "ModemManager.service")),
          "modem: ModemManager and lpl-modem-enable enabled, mobile data not")


def check_netconsole(path, release):
    """Kernel log over USB to the laptop: in dev images, off by default; never in a
    release image (also release.sh)."""
    conf = debugfs(path, "cat /etc/lpl/device.conf").decode()
    keys = re.findall(r"^netconsole=(.*)$", conf, re.M)
    there = [f for f in NETCONSOLE_FILES if exists(path, f)]
    if release:
        check(not there and not keys, "release: no netconsole (dev images only)",
              " ".join(there + [f"netconsole={k}" for k in keys]))
        return
    check(len(there) == len(NETCONSOLE_FILES)
          and "Mode:  0755" in debugfs(path, f"stat {NETCONSOLE_FILES[0]}").decode(),
          "netconsole (dev image): script, unit, udev rule", "missing " + " ".join(
              f for f in NETCONSOLE_FILES if f not in there) if len(there) < 3 else "")
    check(keys == ["off"], "netconsole off by default (device.conf netconsole=off)", " ".join(keys))
    check(b"netconsole_on" in debugfs(path, "cat /usr/share/lpl/usb-gadget.sh"),
          "usb-gadget.sh keeps usb0 at shutdown while netconsole is on")


def check_image_identity(path, osr):
    """Which image this is (image/os-release.sh): IMAGE_ID is the file's name; the commit
    and the build aren't compared with this checkout (release-assets.sh does, in CI)."""
    values = dict(l.split("=", 1) for l in osr.splitlines() if "=" in l)
    name = os.path.basename(path)[:-len(".rootfs.img")]
    for key, pattern in (("IMAGE_ID", re.escape(name)),
                         ("IMAGE_VERSION", r"[0-9a-f]{40}(-dirty)?|unknown"),
                         ("BUILD_ID", r"[0-9]+|local")):
        value = values.get(key, "")
        check(re.fullmatch(pattern, value) is not None, f"os-release {key}", value or "missing")


def check_rootfs(path, boot, firstboot, release=False):
    print(f"{os.path.basename(path)} ({os.path.getsize(path) / 2**30:.2f} GiB apparent, "
          f"{os.stat(path).st_blocks * 512 / 2**30:.2f} GiB on disk)")
    with open(path, "rb") as f:
        f.seek(1024)
        sb = f.read(1024)
    if not check(struct.unpack("<H", sb[0x38:0x3A])[0] == 0xEF53, "ext4 superblock"):
        return
    uuid = fmt_uuid(sb[0x68:0x78])
    blocks = struct.unpack("<I", sb[4:8])[0] | (struct.unpack("<I", sb[0x150:0x154])[0] << 32)
    bsize = 1024 << struct.unpack("<I", sb[0x18:0x1C])[0]
    check(bsize == 4096, "block size 4096 (UFS)", str(bsize))
    # exactly: fastboot splits a raw image into 4096-byte blocks, and a remainder makes
    # the flash fail ("don't care size ... is not a multiple of the block size")
    slack = os.path.getsize(path) - blocks * bsize
    check(slack == 0, "filesystem fills the image exactly (no partition table, fastboot)",
          f"{blocks * bsize} B, {slack} B left over")
    check(uuid == boot.get("uuid"), "UUID = cmdline mobile.root", uuid)

    if not shutil.which("debugfs"):
        check(False, "debugfs available (e2fsprogs) for the content checks")
        return
    kver = boot.get("kver", "?")
    check(exists(path, f"/usr/lib/modules/{kver}/modules.dep"), f"modules for {kver} (modules.dep)")
    dtb = debugfs(path, f"cat /usr/lib/linux-image-{kver}/qcom/sdm845-oneplus-enchilada.dtb")
    check(dtb and dtb == boot.get("dtb"), "DTB in the rootfs = DTB in boot.img")
    initrd = debugfs(path, f"cat /boot/initrd.img-{kver}")
    check(initrd and initrd == boot.get("ramdisk"), "initrd in the rootfs = ramdisk in boot.img")
    builtin = debugfs(path, f"cat /usr/lib/modules/{kver}/modules.builtin").decode()
    packed = cpio_names(boot.get("ramdisk", b""))
    for mod in ROOT_MODULES:
        inside = f"/{mod}.ko\n" in builtin
        in_initrd = any(re.search(rf"/{mod}\.ko(\.\w+)?$", n) for n in packed)
        check(inside or in_initrd, f"root storage: {mod}",
              "built in" if inside else "module in the initrd" if in_initrd else "missing")

    osr = debugfs(path, "cat /usr/lib/os-release").decode()
    check('NAME="Linux Pocket Lab"' in osr.splitlines() and "ID=debian" in osr.splitlines()
          and 'PRETTY_NAME="Linux Pocket Lab (Debian ' in osr,
          "os-release: Linux Pocket Lab, ID=debian (ADR 0025)")
    check_image_identity(path, osr)
    check_firewall(path, kver, builtin)
    check_modem(path)

    conf = debugfs(path, "cat /etc/lpl/device.conf").decode()
    check(re.search(r"^internal_output=DSI-1$", conf, re.M) is not None, "device.conf internal_output=DSI-1")
    want = "no" if firstboot else "yes"
    check(re.search(rf"^lock_on_start={want}$", conf, re.M) is not None,
          f"device.conf lock_on_start={want}" + (" (first-boot variant)" if firstboot else ""))
    check(b"fission.autostart\", true" in debugfs(path, "cat /etc/firefox-esr/lpl-device.js"),
          "Firefox site isolation on (lpl-device.js)")
    fstab = debugfs(path, "cat /etc/fstab").decode()
    check(re.search(rf"^UUID={uuid}\s+/\s+ext4\s+\S*x-systemd\.growfs", fstab, re.M) is not None,
          "fstab: / by UUID with x-systemd.growfs")
    if not release:
        check(len(debugfs(path, "cat /home/phone/.ssh/authorized_keys").strip()) > 0,
              "SSH key injected (/home/phone/.ssh/authorized_keys)")
    check(b"PasswordAuthentication no" in debugfs(path, "cat /etc/ssh/sshd_config.d/lpl.conf"),
          "sshd: keys only")
    check(b"Pin-Priority: -1" in debugfs(path, "cat /etc/apt/preferences.d/lpl-mobian"),
          "apt pins for Mobian (ADR 0013)")
    pins = debugfs(path, "cat /etc/apt/preferences.d/lpl-mobian").decode()
    check(f"Package: {KERNEL_PKG}\nPin: version {KERNEL}\nPin-Priority: 100\n" in pins,
          f"apt pin: {KERNEL_PKG} = {KERNEL} (no upgrade on the phone)")
    check(f"Package: alsa-ucm-conf\nPin: version {PINNED['alsa-ucm-conf'][0]}\nPin-Priority: 600\n"
          in pins, f"apt pin: alsa-ucm-conf = {PINNED['alsa-ucm-conf'][0]} at 600 (above Debian's)")
    # install-pinned.sh's record: each pinned .deb with the list's SHA-256, from Mobian or
    # our copy (ADR 0013)
    rec = {l.split("\t")[0]: l.split("\t")[1:] for l in
           debugfs(path, "cat /usr/share/lpl/pinned-packages.txt").decode().splitlines()
           if l.count("\t") == 3 and not l.startswith("#")}
    check(sorted(rec) == sorted(PINNED) and all(
              rec[p][:2] == [v, h] and (rec[p][2] == "mobian" or rec[p][2].startswith("copy pin-"))
              for p, (v, h) in PINNED.items()),
          "pinned packages as listed (pinned-packages.txt), from Mobian or our copy",
          "; ".join(f"{p} {r[0]} {r[2]}" for p, r in sorted(rec.items())))
    check(not exists(path, "/var/cache/lpl-pinned"), "no copies left in the image (/var/cache/lpl-pinned)")
    msrc = debugfs(path, "cat /etc/apt/sources.list.d/mobian.sources").decode()
    check(re.search(r"^Suites: trixie trixie-updates$", msrc, re.M) is not None,
          "Mobian source: trixie + trixie-updates (no forky)")
    check(b'Acquire::Retries "3";' in debugfs(path, "cat /etc/apt/apt.conf.d/80-lpl-retries"),
          "apt retries 3 times (80-lpl-retries)")
    # journald syncs every 30 s (crash evidence); no other drop-in (Mobian's) sets it too
    others = []
    for d in ("/etc/systemd/journald.conf.d", "/usr/lib/systemd/journald.conf.d"):
        for line in debugfs(path, f"ls -p {d}").decode().splitlines():
            parts = line.split("/")
            if len(parts) > 5 and parts[5] not in (".", "..", "") and parts[5] != "lpl.conf":
                if b"SyncIntervalSec" in debugfs(path, f"cat {d}/{parts[5]}"):
                    others.append(f"{d}/{parts[5]}")
    check(b"\nSyncIntervalSec=30s\n" in debugfs(path, "cat /etc/systemd/journald.conf.d/lpl.conf")
          and not others, "journald syncs every 30 s (journald.conf.d/lpl.conf)", " ".join(others))
    hard = debugfs(path, "cat /etc/sysctl.d/90-lpl-hardening.conf")
    check(b"\ndev.tty.legacy_tiocsti = 0\n" in hard and b"\nkernel.yama.ptrace_scope = 1\n" in hard,
          "hardening sysctls: legacy_tiocsti 0, ptrace_scope 1 (ADR 0022 note)")
    sources = debugfs(path, "cat /etc/apt/sources.list").decode()
    for suite in ("trixie", "trixie-updates", "trixie-security"):
        check(re.search(rf"^deb \S+ {suite} main non-free-firmware$", sources, re.M) is not None,
              f"Debian source: {suite} main non-free-firmware")
    check(b"Type: symlink" in debugfs(path, "stat /etc/resolv.conf"),
          "/etc/resolv.conf is systemd-resolved's symlink again")
    check(exists(path, "/etc/systemd/system/sleep.target.requires/lpl-sleep.service"),
          "lpl-sleep.service: lock before suspend (ADR 0018)")
    keys = [k for k in ("rsa", "ecdsa", "ed25519") if exists(path, f"/etc/ssh/ssh_host_{k}_key")]
    check(not keys, "no SSH host keys in the image (made on the first boot, ADR 0019)", " ".join(keys))
    check(exists(path, "/etc/systemd/system/ssh.service.wants/lpl-ssh-keys.service"),
          "lpl-ssh-keys.service enabled")
    check(b"zoneinfo/" in debugfs(path, "stat /etc/localtime"), "time zone set (/etc/localtime)")
    for rc in ("/etc/skel/.bashrc", "/home/phone/.bashrc"):
        check(b"\n. /usr/share/lpl/bashrc\n" in debugfs(path, f"cat {rc}"),
              f"persistent shell history sourced in {rc}")
    juicer = debugfs(path, "cat /etc/systemd/system/droid-juicer.service.d/lpl-wait-for-partitions.conf")
    check(b"\nExecStartPre=/usr/bin/udevadm settle" in juicer,
          "droid-juicer waits for udev before reading the Android partitions")
    check(b"\nExecStartPre=/usr/sbin/modprobe -a vfat\n" in juicer,
          "droid-juicer loads the FAT driver first (a module in 6.18)")
    manual = "/usr/share/lpl/agents/AGENTS.md"
    check(len(debugfs(path, f"cat {manual}").strip()) > 0, f"agent manual {manual} (ADR 0020)")
    check(f"\n@{manual}\n".encode() in debugfs(path, "cat /home/phone/AGENTS.md")
          and b'Fast link dest: "AGENTS.md"' in debugfs(path, "stat /home/phone/CLAUDE.md"),
          "~/AGENTS.md points to the manual, ~/CLAUDE.md -> AGENTS.md")
    listed = debugfs(path, "cat /usr/share/lpl/image-packages.txt")
    check(b"\ngit\t" in listed and b"\ndroid-juicer\t" in listed and exists(path, "/usr/bin/git"),
          "git installed; image package list (phonectl user export, ADR 0020)")
    # sudo and root (ADR 0020)
    sudoers = debugfs(path, "cat /etc/sudoers.d/50-lpl").decode()
    check("\nDefaults:phone rootpw\n" in sudoers and "\nDefaults:phone timestamp_timeout=0\n" in sudoers
          and "Mode:  0440" in debugfs(path, "stat /etc/sudoers.d/50-lpl").decode(),
          "sudo: root's password, every time (sudoers.d/50-lpl, 0440)")
    names = {line.split("/")[5] for line in
             debugfs(path, "ls -p /etc/sudoers.d").decode().splitlines() if line.count("/") > 5}
    check(names - {".", ".."} == {"README", "50-lpl"}, "no other sudoers files",
          " ".join(sorted(names)))
    check(b"pam_faillock.so" in debugfs(path, "cat /etc/pam.d/lpl-sudo"),
          "sudo rate limit (/etc/pam.d/lpl-sudo)")
    groups = [line.split(":") for line in debugfs(path, "cat /etc/group").decode().splitlines()]
    mine = sorted(g[0] for g in groups if "phone" in g[3].split(","))
    check("sudo" in mine and not {"input", "video"} & set(mine),
          "phone not in input or video", " ".join(mine))
    root = [line.split(":") for line in debugfs(path, "cat /etc/shadow").decode().splitlines()
            if line.startswith("root:")]
    check(bool(root) and root[0][1][:1] in ("*", "!"), "root has no password")
    check_first_boot_id(path)
    if release:
        check_release(path)
    else:
        key = debugfs(path, "cat /root/.ssh/authorized_keys")
        check(len(key.strip()) > 0 and key == debugfs(path, "cat /home/phone/.ssh/authorized_keys"),
              "root: the injected SSH key (own builds)")
    check(b"\nPermitRootLogin prohibit-password\n" in debugfs(path, "cat /etc/ssh/sshd_config.d/lpl.conf"),
          "sshd: root with a key only")
    # sound card workaround (ADR 0013)
    check(exists(path, "/etc/systemd/system/multi-user.target.wants/lpl-adsp-link.service"),
          "lpl-adsp-link.service enabled")
    check("Mode:  0755" in debugfs(path, "stat /usr/share/lpl/adsp-link.sh").decode()
          and exists(path, "/usr/bin/qrtr-lookup"),
          "adsp-link.sh executable, qrtr-lookup present (sound card workaround)")
    # SSH over USB (docs/first-boot-checklist.md section 0)
    check(exists(path, "/etc/systemd/system/multi-user.target.wants/lpl-usb-gadget.service"),
          "lpl-usb-gadget.service enabled")
    check(b"Address=10.66.0.1/24" in debugfs(path, "cat /etc/systemd/network/10-usb0.network"),
          "usb0: 10.66.0.1/24 (10-usb0.network)")
    check(b"usb-gadget.sh unplugged" in debugfs(path, "cat /etc/udev/rules.d/90-lpl-usb-unplug.rules")
          and b"unplugged) unplugged" in debugfs(path, "cat /usr/share/lpl/usb-gadget.sh"),
          "USB unplug resets the gadget (else dwc3 refuses every suspend)")
    # a kernel upgrade on the phone keeps the DTB property: our hook runs before Mobian's
    # zz-qcom-bootimg (run-parts' order), which packs the DTB into boot.img
    hooks = sorted(line.split("/")[5] for line in
                   debugfs(path, "ls -p /etc/kernel/postinst.d").decode().splitlines()
                   if line.count("/") > 5 and line.split("/")[5] not in (".", "..", ""))
    check("zy-lpl-dtb" in hooks and "zz-qcom-bootimg" in hooks
          and hooks.index("zy-lpl-dtb") < hooks.index("zz-qcom-bootimg")
          and "Mode:  0755" in debugfs(path, "stat /etc/kernel/postinst.d/zy-lpl-dtb").decode()
          and "Mode:  0755" in debugfs(path, "stat /usr/share/lpl/dtb-quirks.py").decode(),
          "kernel hook zy-lpl-dtb (DTB properties) runs before zz-qcom-bootimg", " ".join(hooks))
    check(exists(path, "/usr/share/initramfs-tools/hooks/qcom-firmware")
          and exists(path, "/usr/share/initramfs-tools/scripts/init-premount/mobile-root"),
          "initramfs: qcom-firmware hook and mobile-root scripts (qcom-phone-utils)")
    check(exists(path, "/etc/systemd/system/multi-user.target.wants/qbootctl.service"),
          "qbootctl.service enabled (marks the A/B slot good)")
    check_netconsole(path, release)
    check(b'DRIVER=="ipa"' in debugfs(path, "cat /etc/udev/rules.d/90-lpl-no-wake-on-mobile-data.rules"),
          "mobile data packets don't wake the phone (IPA power/wakeup disabled)")
    left = [f for f in ("/usr/lib/systemd/system/mobile-usb-gadget.service",
                        "/usr/lib/systemd/system/mobile-usb-network-setup.service",
                        "/usr/sbin/NetworkManager", "/etc/NetworkManager")
            if exists(path, f)]
    check(not left, "no NetworkManager, no Mobian USB networking (trim, ADR 0013)", " ".join(left))
    check(exists(path, "/usr/share/alsa/ucm2/OnePlus/enchilada/HiFi.conf"),
          "UCM profile ucm2/OnePlus/enchilada/HiFi.conf")
    # no saved mixer state (ADR 0026 note, 2026-12-08): a restored one loses HiFi; the card
    # starts from the driver's defaults + the UCM boot sequence (alsactl init) instead
    rule = [line for line in debugfs(path, "cat /etc/udev/rules.d/90-alsa-restore.rules")
            .decode().splitlines() if line.strip() and not line.startswith("#")]
    dropin = debugfs(path, "cat /etc/systemd/system/alsa-restore.service.d/lpl-no-saved-state.conf").decode()
    check(len(rule) == 1 and "alsactl" in rule[0] and " init " in rule[0] and "restore" not in rule[0]
          and "\nExecStart=\n" in dropin and " init\n" in dropin and "\nExecStop=\n" in dropin,
          "no saved mixer state: alsactl init instead of restore (udev rule, alsa-restore drop-in), no store")
    # sound (ADR 0026): PipeWire enabled for the user, our WirePlumber choices
    check(exists(path, "/etc/systemd/user/sockets.target.wants/pipewire.socket")
          and exists(path, "/etc/systemd/user/pipewire.service.wants/wireplumber.service")
          and b"__Headphones__sink" in debugfs(path, "cat /etc/wireplumber/wireplumber.conf.d/50-lpl.conf"),
          "PipeWire + WirePlumber enabled as user services; headphones rule (ADR 0026)")
    dconf = debugfs(path, "cat /etc/lpl/device.conf")
    check(b"\nvolume_controls=" not in dconf, "device.conf: no ALSA volume_* keys (PipeWire, ADR 0026)")
    check(b"\nnotch_height=32\n" in dconf, "device.conf notch_height=32 (status bar)")
    check(b"\nscale=2.5\n" in dconf and b"\nkeyboard_height=280\n" in dconf,
          "device.conf scale=2.5, keyboard_height=280 (not on the cmdline)")
    check(b"\nbrowser_preload=yes\n" in dconf, "device.conf browser_preload=yes")
    check(b"address=127.0.0.1" in debugfs(path, "cat /usr/share/lpl/wayvnc.config"),
          "wayvnc: localhost only (wayvnc.config)")
    # Wi-Fi: iwd alone (setup-wifi.sh)
    check(exists(path, "/etc/systemd/system/multi-user.target.wants/iwd.service"), "iwd.service enabled")
    iwd = debugfs(path, "cat /etc/iwd/main.conf").decode()
    check(re.search(r"^EnableNetworkConfiguration=true$", iwd, re.M) is not None,
          "iwd does DHCP itself (EnableNetworkConfiguration=true)")
    check(exists(path, "/usr/lib/firmware/regulatory.db-debian"), "wireless-regdb (regulatory.db)")
    check(exists(path, "/etc/systemd/system/sysinit.target.wants/systemd-timesyncd.service"),
          "systemd-timesyncd enabled (ADR 0016)")


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__ or "usage: check-oneplus6.py DIR")
    boots = sorted(glob.glob(os.path.join(sys.argv[1], "*.boot.img")))
    if not boots:
        sys.exit(f"check-oneplus6: no *.boot.img in {sys.argv[1]} — run make image-oneplus6")
    for boot_img in boots:
        name = boot_img[:-len(".boot.img")]
        firstboot = name.endswith("-firstboot")
        release = name.endswith("-release")
        print(f"== {os.path.basename(name)}")
        boot = check_boot(boot_img, firstboot)
        rootfs = name + ".rootfs.img"
        if check(os.path.exists(rootfs), "rootfs image present", os.path.basename(rootfs)):
            check_rootfs(rootfs, boot, firstboot, release)
        pkgs = name + ".packages.txt"
        if check(os.path.exists(pkgs), "package list present"):
            lines = dict(l.split("\t", 1) for l in open(pkgs).read().splitlines() if "\t" in l)
            kpkgs = [f"{p} {v}" for p, v in lines.items() if re.fullmatch(r"linux-image-.*-sdm845", p)]
            missing = [p for p in DEVICE_PACKAGES if p not in lines]
            check(not missing, f"explicit device package list ({len(DEVICE_PACKAGES)} packages)",
                  "missing " + " ".join(missing) if missing else "")
            gone = [p for p in DROPPED if p in lines]
            check(not gone, "no Mobian metapackage, NetworkManager or other trimmed package",
                  " ".join(gone))
            check(kpkgs == [f"{KERNEL_PKG} {KERNEL}"],
                  f"one sdm845 kernel package, pinned: {KERNEL_PKG} {KERNEL}", ", ".join(kpkgs))
            ucm = lines.get("alsa-ucm-conf", "")
            check(ucm == PINNED["alsa-ucm-conf"][0] and "mobian" in ucm,
                  f"alsa-ucm-conf: Mobian's, pinned {PINNED['alsa-ucm-conf'][0]} (OnePlus 6 UCM, ADR 0013)", ucm)
            for pkg in ("busybox", "iwd", "wireless-regdb", "alsa-utils", "systemd-timesyncd",
                        "gir1.2-gtklayershell-0.1", "nftables",
                        "pipewire", "pipewire-pulse", "wireplumber", "pipewire-alsa"):   # ADR 0026
                check(pkg in lines, f"{pkg} installed", lines.get(pkg, ""))
            # wayvnc only in dev images (ADR 0015): first-boot yes, locked user image no
            vnc = sorted(p for p in lines if p == "wayvnc" or p.startswith("libneatvnc"))
            if firstboot:
                check("wayvnc" in lines, "wayvnc installed (first-boot = dev image, ADR 0015)",
                      lines.get("wayvnc", ""))
            else:
                check(not vnc, "no wayvnc / libneatvnc (user image, ADR 0015)", " ".join(vnc))
            print(f"     {len(lines)} packages")
    print(f"check-oneplus6: {'FAILED, ' + str(failures) + ' check(s)' if failures else 'all checks passed'}")
    sys.exit(1 if failures else 0)


if __name__ == "__main__":
    main()
