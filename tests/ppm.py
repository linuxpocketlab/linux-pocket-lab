#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Look at a QEMU screendump (binary PPM) without SSH into the VM (tests/release-vm.sh).

    python3 tests/ppm.py keypad FILE.ppm [OUT.png]
        exit 0 if the lock screen's PIN pad is shown: its key colour (#262626, lock.py's
        CSS) covers at least 3 % of the lower half. OUT.png: also save it as a PNG.

Stdlib only.
"""
import struct
import sys
import zlib

KEY = bytes((0x26, 0x26, 0x26))


def read_ppm(path):
    data = open(path, "rb").read()
    fields, pos = [], 0
    while len(fields) < 4:                         # P6, width, height, maxval
        while data[pos:pos + 1].isspace():
            pos += 1
        if data[pos:pos + 1] == b"#":
            pos = data.index(b"\n", pos) + 1
            continue
        end = pos
        while not data[end:end + 1].isspace():
            end += 1
        fields.append(data[pos:end])
        pos = end
    if fields[0] != b"P6" or fields[3] != b"255":
        sys.exit(f"ppm.py: {path}: not an 8-bit binary PPM")
    w, h = int(fields[1]), int(fields[2])
    return w, h, data[pos + 1:pos + 1 + w * h * 3]


def write_png(path, w, h, rgb):
    def chunk(kind, body):
        return (struct.pack(">I", len(body)) + kind + body
                + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF))
    rows = b"".join(b"\0" + rgb[y * w * 3:(y + 1) * w * 3] for y in range(h))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(rows, 6)) + chunk(b"IEND", b""))


def main():
    if len(sys.argv) not in (3, 4) or sys.argv[1] != "keypad":
        sys.exit(__doc__)
    w, h, rgb = read_ppm(sys.argv[2])
    if len(sys.argv) == 4:
        write_png(sys.argv[3], w, h, rgb)
    lower = rgb[(h // 2) * w * 3:]
    keys = sum(1 for i in range(0, len(lower), 3) if lower[i:i + 3] == KEY)
    share = keys / max(1, len(lower) // 3)
    print(f"keypad colour: {share:.1%} of the lower half")
    sys.exit(0 if share >= 0.03 else 1)


if __name__ == "__main__":
    main()
