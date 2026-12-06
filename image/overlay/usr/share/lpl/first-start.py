#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""First start of a release image (ADR 0022): set the PIN, then the admin password, once.

    printf '%s\\n' SECRET | sudo -n /usr/share/lpl/first-start.py pin|admin

pin    phone's PIN (its login password, which the lock screen checks): 6 to 12 digits.
       Only while /var/lib/lpl/first-start exists; removes it. Called by lock.py.
admin  root's password: 8 to 128 characters, not the PIN. Only while
       /var/lib/lpl/first-start-admin exists and the PIN is set; removes it. Called by
       `phonectl setup` in the main terminal.
sudoers.d/50-lpl allows both to phone without a password; the markers belong to root
(image/release.sh makes them), so afterwards this refuses. Secret on stdin, one line.
Exit: 0 done, 2 bad secret, 3 nothing to do, 4 the same as the PIN, 5 PIN not set yet.
"""
import ctypes
import ctypes.util
import fcntl
import os
import subprocess
import sys
import syslog

DIR = "/var/lib/lpl"
PIN_MARK = f"{DIR}/first-start"
ADMIN_MARK = f"{DIR}/first-start-admin"
USER = "phone"
PIN_LEN = (6, 12)
ADMIN_LEN = (8, 128)


def fail(code, msg):
    print(f"first-start: {msg}", file=sys.stderr)
    sys.exit(code)


def shadow_hash(user):
    with open("/etc/shadow") as f:
        for line in f:
            fields = line.split(":")
            if fields[0] == user:
                return fields[1]
    return ""


def same_as(user, secret):
    """True if secret is user's current password (libcrypt, as PAM checks it)."""
    stored = shadow_hash(user)
    if not stored or stored[0] in "*!":
        return False
    lib = ctypes.CDLL(ctypes.util.find_library("crypt") or "libcrypt.so.1")
    lib.crypt.restype = ctypes.c_char_p
    lib.crypt.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
    out = lib.crypt(secret.encode(), stored.encode())
    return out is not None and out.decode() == stored


def set_password(user, secret):
    subprocess.run(["chpasswd"], input=f"{user}:{secret}\n", text=True, check=True)


def done(mark, what):
    os.remove(mark)
    syslog.openlog("lpl-first-start")
    syslog.syslog(f"{what} set")
    subprocess.run(["journalctl", "--sync"], stderr=subprocess.DEVNULL)
    os.sync()


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in ("pin", "admin"):
        fail(2, "usage: first-start.py pin|admin (secret on stdin)")
    with open("/run/lpl-first-start.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)           # two taps: one change
        secret = sys.stdin.readline().rstrip("\n")
        if sys.argv[1] == "pin":
            if not os.path.exists(PIN_MARK):
                fail(3, "not a first start (the PIN is set already)")
            if not (secret.isascii() and secret.isdigit() and PIN_LEN[0] <= len(secret) <= PIN_LEN[1]):
                fail(2, f"the PIN must be {PIN_LEN[0]} to {PIN_LEN[1]} digits")
            set_password(USER, secret)
            # no wrong attempts carried over into the first unlock (pam.d/lpl-lock's tally)
            try:
                os.remove(f"{DIR}/faillock/{USER}")
            except FileNotFoundError:
                pass
            done(PIN_MARK, f"PIN of {USER}")
        else:
            if not os.path.exists(ADMIN_MARK):
                fail(3, "not a first start (the admin password is set already)")
            if os.path.exists(PIN_MARK):
                fail(5, "set the PIN first")
            if not ADMIN_LEN[0] <= len(secret) <= ADMIN_LEN[1]:
                fail(2, f"the admin password must have {ADMIN_LEN[0]} to {ADMIN_LEN[1]} characters")
            if not secret.isprintable():
                fail(2, "the admin password can't contain control characters")
            if same_as(USER, secret):
                fail(4, "the admin password must not be the PIN")
            set_password("root", secret)
            subprocess.run(["faillock", "--user", "root", "--reset"], stderr=subprocess.DEVNULL)
            done(ADMIN_MARK, "admin (root) password")


if __name__ == "__main__":
    main()
