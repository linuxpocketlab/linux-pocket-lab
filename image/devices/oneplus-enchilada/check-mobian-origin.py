#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Build-time guard for ADR 0013 (runs in the chroot after the device packages): every
# installed package whose version only repo.mobian.org has must be on the allow-list
# in /etc/apt/preferences.d/lpl-mobian, and every allow-list entry must match one such
# package (so the pins do what they say: 2 since the trim, the kernel and alsa-ucm-conf), and a
# package pinned to one version must be at it. A pinned package installed from our copy
# (Mobian dropped that version; install-pinned.sh records it) counts as Mobian's. Fails the
# build otherwise; prints what came from Mobian either way.
import fnmatch
import glob
import subprocess
import sys

PINS = "/etc/apt/preferences.d/lpl-mobian"
RECORD = "/usr/share/lpl/pinned-packages.txt"   # install-pinned.sh


def versions(pattern):
    """(package, version) pairs from apt list files matching pattern."""
    out = set()
    for path in glob.glob("/var/lib/apt/lists/" + pattern):
        pkg = None
        with open(path, encoding="utf-8", errors="replace") as f:
            for line in f:
                if line.startswith("Package: "):
                    pkg = line[9:].strip()
                elif line.startswith("Version: ") and pkg:
                    out.add((pkg, line[9:].strip()))
    return out


def allow_list():
    """Package globs of the pin entries with a priority > 0 for o=Mobian or for one
    version (the pinned kernel), and the pinned versions {package: version}."""
    allowed, pinned, pkgs, release = [], {}, [], ""
    with open(PINS, encoding="utf-8") as f:
        for line in list(f) + [""]:
            line = line.strip()
            if line.startswith("Package:"):
                pkgs = line.split(":", 1)[1].split()
            elif line.startswith("Pin:"):
                release = line
            elif line.startswith("Pin-Priority:"):
                if int(line.split(":", 1)[1]) <= 0:
                    continue
                if release.startswith("Pin: version "):
                    pinned.update(dict.fromkeys(pkgs, release.split()[-1]))
                    allowed += pkgs
                elif "o=Mobian" in release:
                    allowed += pkgs
    return allowed, pinned


mobian = versions("*repo.mobian.org*_Packages")
debian = versions("*debian.org*_Packages")
if not mobian:
    sys.exit("check-mobian-origin: no repo.mobian.org lists - was apt-get update run?")
installed = set(
    tuple(l.split("\t"))
    for l in subprocess.run(
        ["dpkg-query", "-W", "-f", "${Package}\t${Version}\n"],
        capture_output=True, text=True, check=True).stdout.splitlines())

allowed, pinned = allow_list()
with open(RECORD, encoding="utf-8") as f:
    copies = {tuple(l.split("\t")[:2]) for l in f.read().splitlines()
              if not l.startswith("#") and l.split("\t")[3:4] != ["mobian"]}
from_mobian = sorted(p for p in installed if (p in mobian and p not in debian) or p in copies)
bad = [p for p in from_mobian if not any(fnmatch.fnmatch(p[0], g) for g in allowed)]
for name, ver in from_mobian:
    print(f"from Mobian: {name} {ver}" + (" (our copy)" if (name, ver) in copies else "")
          + ("   <-- NOT ALLOWED" if (name, ver) in bad else ""))
print(f"check-mobian-origin: {len(installed)} packages installed, {len(from_mobian)} from Mobian")
unused = [g for g in allowed if not any(fnmatch.fnmatch(n, g) for n, _ in from_mobian)]
print(f"check-mobian-origin: allow-list ({len(allowed)}): {' '.join(allowed)}")
if bad:
    sys.exit(f"check-mobian-origin: {len(bad)} package(s) from Mobian outside the allow-list "
             f"in {PINS} (ADR 0013)")
for name, want in pinned.items():
    got = [v for n, v in installed if n == name]
    if got != [want]:
        sys.exit(f"check-mobian-origin: {name} is pinned to {want}, installed: "
                 f"{' '.join(got) or 'nothing'}")
    print(f"check-mobian-origin: {name} at its pinned version {want}")
if unused or len(from_mobian) != len(allowed):
    sys.exit(f"check-mobian-origin: expected {len(allowed)} packages from Mobian (one per "
             f"allow-list entry), got {len(from_mobian)}; not from Mobian: {' '.join(unused) or '-'}")
