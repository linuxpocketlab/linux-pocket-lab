#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""SSH keys for user phone in root's file /etc/ssh/authorized_keys/phone (ADR 0022).
Used by `phonectl ssh`; the changing commands run as root (sudo asks for the admin
password), and this file checks every key itself.

    ssh-keys.py parse                 public keys on stdin -> JSON (any user)
    ssh-keys.py list                  keys sshd accepts for phone -> JSON (any user)
    ssh-keys.py add SOURCE            add the keys on stdin; SOURCE gh:USER | lp:USER (root)
    ssh-keys.py remove FINGERPRINT    (root)
    ssh-keys.py pair                  (root) take ONE key over USB: listen on 10.66.0.1:2223,
                                      only on the USB interface and only from the other
                                      end of the link, for at most 10 minutes;
                                      show its fingerprint, add it after a "y" on stdin

Keys: ssh-ed25519, ecdsa-sha2-nistp256/384/521, the two FIDO (sk-) types, ssh-rsa with
at least 2048 bits; no options. Logs to the journal (tag lpl-ssh).
"""
import base64
import hashlib
import ipaddress
import json
import os
import re
import socket
import struct
import subprocess
import sys
import syslog
import time

USER = "phone"
KEYS_FILE = f"/etc/ssh/authorized_keys/{USER}"
USER_FILE = f"/home/{USER}/.ssh/authorized_keys"      # own builds also read this one
TYPES = {"ssh-ed25519", "ecdsa-sha2-nistp256", "ecdsa-sha2-nistp384", "ecdsa-sha2-nistp521",
         "sk-ssh-ed25519@openssh.com", "sk-ecdsa-sha2-nistp256@openssh.com", "ssh-rsa"}
RSA_MIN_BITS = 2048
SOURCE = re.compile(r"(gh|lp):[A-Za-z0-9][A-Za-z0-9_.-]{0,38}")
PAIR_ADDR, PAIR_PORT, PAIR_NET = "10.66.0.1", 2223, ipaddress.ip_network("10.66.0.0/24")
PAIR_SECONDS = 600
SO_BINDTODEVICE = getattr(socket, "SO_BINDTODEVICE", 25)


def fail(msg, code=1):
    print(f"ssh-keys: {msg}", file=sys.stderr)
    sys.exit(code)


def log(msg):
    syslog.openlog("lpl-ssh")
    syslog.syslog(msg)


def strings(blob):
    """The length-prefixed fields of an SSH key blob."""
    out, pos = [], 0
    while pos < len(blob):
        if pos + 4 > len(blob):
            raise ValueError("truncated")
        (n,) = struct.unpack(">I", blob[pos:pos + 4])
        if pos + 4 + n > len(blob):
            raise ValueError("truncated")
        out.append(blob[pos + 4:pos + 4 + n])
        pos += 4 + n
    return out


def parse_line(line):
    """{type, fingerprint, comment, line} of one public key line, or raise ValueError."""
    parts = line.strip().split(None, 2)
    if len(parts) < 2:
        raise ValueError("not a public key")
    kind, b64 = parts[0], parts[1]
    comment = parts[2] if len(parts) == 3 else ""
    if kind not in TYPES:
        raise ValueError(f"key type {kind[:40]!r} not accepted")
    try:
        blob = base64.b64decode(b64, validate=True)
        fields = strings(blob)
    except (ValueError, base64.binascii.Error):
        raise ValueError("broken key data")
    if not fields or fields[0].decode(errors="replace") != kind:
        raise ValueError("key data doesn't match its type")
    if kind == "ssh-rsa":
        bits = int.from_bytes(fields[2], "big").bit_length() if len(fields) >= 3 else 0
        if bits < RSA_MIN_BITS:
            raise ValueError(f"RSA key with {bits} bits (at least {RSA_MIN_BITS})")
    fp = "SHA256:" + base64.b64encode(hashlib.sha256(blob).digest()).decode().rstrip("=")
    comment = "".join(c for c in comment if c.isprintable())[:100]
    return {"type": kind, "fingerprint": fp, "comment": comment, "line": f"{kind} {b64}"}


def parse_text(text):
    keys, errors = [], []
    for n, line in enumerate(text.splitlines(), 1):
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        try:
            keys.append(parse_line(line))
        except ValueError as e:
            errors.append(f"line {n}: {e}")
    return keys, errors


def file_keys(path):
    try:
        text = open(path).read()
    except (FileNotFoundError, PermissionError):
        return []
    keys, _ = parse_text(text)
    for k in keys:
        k["file"] = path
    return keys


def write_keys(keys):
    os.makedirs(os.path.dirname(KEYS_FILE), mode=0o755, exist_ok=True)
    tmp = KEYS_FILE + ".new"
    with open(tmp, "w") as f:
        os.fchmod(f.fileno(), 0o644)
        for k in keys:
            f.write(f"{k['line']} {k['comment']}".rstrip() + "\n")
    os.replace(tmp, KEYS_FILE)
    os.sync()


def add(new, label):
    have = file_keys(KEYS_FILE)
    known = {k["fingerprint"] for k in have}
    added = []
    for k in new:
        if k["fingerprint"] in known:
            continue
        k["comment"] = f"{label} {k['comment']}".strip()[:120]
        have.append(k)
        known.add(k["fingerprint"])
        added.append(k)
    write_keys(have)
    for k in added:
        log(f"key added for {USER}: {k['type']} {k['fingerprint']} ({label})")
    return added


def need_root():
    if os.geteuid() != 0:
        fail("run as root (phonectl ssh asks for the admin password)")


def pair():
    need_root()
    out = subprocess.run(["ip", "-j", "-4", "addr"], capture_output=True, text=True).stdout
    dev = next((i["ifname"] for i in json.loads(out or "[]")
                for a in i.get("addr_info", []) if a.get("local") == PAIR_ADDR), None)
    if not dev:
        fail(f"no USB link: connect the phone to the laptop by USB ({PAIR_ADDR} not found)")
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.setsockopt(socket.SOL_SOCKET, SO_BINDTODEVICE, dev.encode())   # USB only, never Wi-Fi
    s.bind((PAIR_ADDR, PAIR_PORT))
    s.listen(1)
    end = time.monotonic() + PAIR_SECONDS
    log(f"pairing on {dev} ({PAIR_ADDR}:{PAIR_PORT}) for {PAIR_SECONDS // 60} min")
    print(f"Pairing is on for {PAIR_SECONDS // 60} minutes, over USB only ({dev}).\n"
          f"On the laptop, in the Linux Pocket Lab checkout:  make pair\n"
          f"  (or: nc {PAIR_ADDR} {PAIR_PORT} < ~/.ssh/id_ed25519.pub)", flush=True)
    while True:
        left = end - time.monotonic()
        if left <= 0:
            log("pairing: no key, off after the time limit")
            fail("no key came in 10 minutes: pairing is off")
        s.settimeout(left)
        try:
            conn, (peer, _) = s.accept()
        except socket.timeout:
            continue
        # Only the laptop's side of the USB link. A program on the phone itself reaches
        # this socket too (local traffic isn't stopped by the interface binding), but its
        # source address is the phone's own: ignored, pairing goes on waiting.
        if ipaddress.ip_address(peer) not in PAIR_NET or peer == PAIR_ADDR:
            log(f"pairing: ignored a connection from {peer}")
            conn.close()
            continue
        break
    s.close()
    conn.settimeout(30)
    data = b""
    try:
        while b"\n" not in data and len(data) < 16384:
            chunk = conn.recv(4096)
            if not chunk:
                break
            data += chunk
    except socket.timeout:
        pass
    try:
        key = parse_line(data.decode(errors="replace").split("\n")[0])
    except ValueError as e:
        conn.sendall(f"refused: {e}\n".encode())
        log(f"pairing: refused a key from {peer}: {e}")
        fail(f"the key from {peer} was refused: {e}. Pairing is off.")
    print(f"\nKey from {peer}:\n  {key['type']}  {key['fingerprint']}  {key['comment']}\n"
          "Is this the fingerprint the laptop shows? Add this key? [y/N] ", end="", flush=True)
    answer = sys.stdin.readline().strip().lower()
    if answer not in ("y", "yes"):
        conn.sendall(b"refused on the phone\n")
        log(f"pairing: key {key['fingerprint']} from {peer} refused by the user")
        print("Not added. Pairing is off.")
        sys.exit(1)
    add([key], f"paired-{time.strftime('%Y-%m-%d')}")
    conn.sendall(b"added\n")
    conn.close()
    print("Added. Pairing is off.")


def main():
    cmd, args = (sys.argv[1], sys.argv[2:]) if len(sys.argv) > 1 else ("", [])
    if cmd == "parse" and not args:
        keys, errors = parse_text(sys.stdin.read(65536))
        print(json.dumps({"keys": keys, "errors": errors}))
    elif cmd == "list" and not args:
        print(json.dumps(file_keys(KEYS_FILE) + file_keys(USER_FILE)))
    elif cmd == "add" and len(args) == 1:
        need_root()
        if not SOURCE.fullmatch(args[0]):
            fail("SOURCE: gh:USER or lp:USER")
        keys, errors = parse_text(sys.stdin.read(65536))
        if errors or not keys:
            fail("; ".join(errors) or "no keys")
        added = add(keys, args[0])
        print(f"{len(added)} key(s) added, {len(keys) - len(added)} already there")
    elif cmd == "remove" and len(args) == 1:
        need_root()
        have = file_keys(KEYS_FILE)
        keep = [k for k in have if k["fingerprint"] != args[0]]
        if len(keep) == len(have):
            fail(f"no key {args[0]} in {KEYS_FILE}")
        write_keys(keep)
        log(f"key removed for {USER}: {args[0]}")
        print("removed")
    elif cmd == "pair" and not args:
        pair()
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
