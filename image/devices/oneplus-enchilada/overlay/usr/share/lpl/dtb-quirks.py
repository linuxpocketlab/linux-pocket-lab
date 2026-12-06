#!/usr/bin/python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Properties the OnePlus 6 needs in the kernel package's DTB, added in place.

    dtb-quirks.py [--check] DTB...

USB 2 link power management (LPM, the L1 sleep state) off for the USB controller (dwc3,
node usb@a600000): with LPM a host puts the idle link to sleep every few seconds, and
now and then the controller doesn't come out of it again. It stays in "Sleep" or "Early
Suspend" without an interrupt, the host sees an empty port, and only a dwc3 driver rebind
or a restart brings the USB network back (seen 9 to 26 min after a plug, 2026-12-04,
ADR 0013 note). snps,usb2-gadget-lpm-disable: dwc3 no longer offers LPM to the host.

Run by /etc/kernel/postinst.d/zy-lpl-dtb at every kernel install, before Mobian's
zz-qcom-bootimg packs the DTB into boot.img, and by bootimg.sh at build time. Adding a
property that is there already changes nothing. --check only reports: exit 1 if one is
missing. Python standard library only (no dtc on the phone).
"""
import os
import struct
import sys

# (node name, one of its compatibles, boolean property to add)
QUIRKS = [("usb@a600000", ("snps,dwc3", "qcom,snps-dwc3"), "snps,usb2-gadget-lpm-disable")]

MAGIC = 0xD00DFEED
FDT_BEGIN_NODE, FDT_END_NODE, FDT_PROP, FDT_NOP, FDT_END = 1, 2, 3, 4, 9


class FdtError(Exception):
    pass


def header(blob):
    if len(blob) < 40:
        raise FdtError("too short for a DTB")
    h = struct.unpack(">10I", blob[:40])
    if h[0] != MAGIC:
        raise FdtError("not a DTB (bad magic)")
    keys = ("magic", "totalsize", "off_struct", "off_strings", "off_rsvmap", "version",
            "last_comp", "boot_cpuid", "size_strings", "size_struct")
    h = dict(zip(keys, h))
    if h["version"] < 17:
        raise FdtError(f"DTB version {h['version']} (need 17)")
    if not (h["off_rsvmap"] <= h["off_struct"]
            and h["off_struct"] + h["size_struct"] <= h["off_strings"]
            and h["off_strings"] + h["size_strings"] <= h["totalsize"] <= len(blob)):
        raise FdtError("unexpected block layout")
    return h


def nodes(blob):
    """[(name, offset of its first property, {property: value})] for every node."""
    h = header(blob)
    strings = h["off_strings"]

    def cstr(off):
        return blob[off:blob.index(b"\0", off)].decode()

    out, stack = [], []
    pos, end = h["off_struct"], h["off_struct"] + h["size_struct"]
    while pos < end:
        (tok,) = struct.unpack(">I", blob[pos:pos + 4])
        pos += 4
        if tok == FDT_BEGIN_NODE:
            name = cstr(pos)
            pos = (pos + len(name) + 1 + 3) & ~3
            node = (name, pos, {})
            out.append(node)
            stack.append(node)
        elif tok == FDT_END_NODE:
            if not stack:
                raise FdtError("unbalanced nodes")
            stack.pop()
        elif tok == FDT_PROP:
            ln, nameoff = struct.unpack(">II", blob[pos:pos + 8])
            if stack:
                stack[-1][2][cstr(strings + nameoff)] = blob[pos + 8:pos + 8 + ln]
            pos = (pos + 8 + ln + 3) & ~3
        elif tok == FDT_NOP:
            continue
        elif tok == FDT_END:
            return out
        else:
            raise FdtError(f"bad token {tok} at {pos - 4}")
    raise FdtError("no FDT_END")


def find(blob, name, compatibles):
    found = [n for n in nodes(blob) if n[0] == name
             and set(n[2].get("compatible", b"").decode(errors="replace").split("\0"))
             & set(compatibles)]
    if len(found) != 1:
        raise FdtError(f"{len(found)} nodes {name} with compatible {' or '.join(compatibles)}")
    return found[0]


def add_bool(blob, at, prop):
    """The DTB with an empty property `prop` inserted at struct offset `at`."""
    h = header(blob)
    st, ss = h["off_struct"], h["off_strings"]
    strings = blob[ss:ss + h["size_strings"]] + prop.encode() + b"\0"
    tok = struct.pack(">III", FDT_PROP, 0, h["size_strings"])
    structs = blob[st:at] + tok + blob[at:st + h["size_struct"]]
    gap = blob[st + h["size_struct"]:ss]              # padding between the blocks, kept
    tail = blob[ss + h["size_strings"]:h["totalsize"]]
    new = bytearray(blob[:st] + structs + gap + strings + tail)
    off_strings = st + len(structs) + len(gap)
    struct.pack_into(">II", new, 4, len(new), h["off_struct"])
    struct.pack_into(">I", new, 12, off_strings)
    struct.pack_into(">II", new, 32, len(strings), len(structs))
    return bytes(new)


def apply(blob):
    """(the DTB with every quirk, [properties added])"""
    added = []
    for name, compatibles, prop in QUIRKS:
        _, at, props = find(blob, name, compatibles)
        if prop not in props:
            blob = add_bool(blob, at, prop)
            if prop not in find(blob, name, compatibles)[2]:
                raise FdtError(f"{prop} not readable after adding it")
            added.append(f"{name}: {prop}")
    return blob, added


def main(argv):
    check = "--check" in argv
    paths = [a for a in argv if a != "--check"]
    if not paths:
        print(__doc__.strip().splitlines()[2].strip(), file=sys.stderr)
        return 2
    rc = 0
    for path in paths:
        with open(path, "rb") as f:
            blob = f.read()
        try:
            new, added = apply(blob)
        except FdtError as e:
            print(f"dtb-quirks: {path}: {e}", file=sys.stderr)
            return 1
        if not added:
            print(f"dtb-quirks: {path}: all set")
        elif check:
            print(f"dtb-quirks: {path}: missing {', '.join(added)}")
            rc = 1
        else:
            tmp = f"{path}.lpl-tmp"
            with open(tmp, "wb") as f:
                f.write(new)
                f.flush()
                os.fsync(f.fileno())
            os.chmod(tmp, os.stat(path).st_mode & 0o7777)
            os.replace(tmp, path)
            print(f"dtb-quirks: {path}: added {', '.join(added)}")
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
