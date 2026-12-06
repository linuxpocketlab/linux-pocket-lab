#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""The firewall's state and its safe replacement on a running system (ADR 0024). The
rules are /etc/nftables.conf (table inet lpl), loaded at boot by nftables.service.

    firewall.py status           JSON: loaded, checksum, enabled, source (any user)
    firewall.py record           (root) write what is loaded to /run/lpl-firewall.json
    firewall.py try [SECONDS]    (root) load the rules on stdin now; after SECONDS (60)
                                 the previous ones come back, unless confirmed.
                                 Prints the trial's token.
    firewall.py confirm TOKEN    (root) keep the trial: becomes /etc/nftables.conf, on
                                 at boot. Run it over a NEW connection: that it arrives
                                 is the proof that the rules still let you in.
    firewall.py revert TOKEN     (root; the trial's timer) put the previous rules back

Only root can ask the kernel for the rules. Others get what the last load, reload or
stop recorded ("source": "record"): rules changed by hand with nft don't show there.
checksum: SHA-256 of the loaded table as nft prints it, without counters.
Used by `phonectl firewall status` and scripts/sync-overlay.sh. Logs to the journal
(tag lpl-firewall).
"""
import contextlib
import fcntl
import hashlib
import json
import os
import secrets
import subprocess
import sys
import syslog

NFT = "/usr/sbin/nft"
TABLE = ("inet", "lpl")
CONF = "/etc/nftables.conf"
RECORD = "/run/lpl-firewall.json"
RUN = "/run/lpl-firewall"          # root only: the pending trial
PENDING = f"{RUN}/pending.json"
SERVICE = "nftables.service"
HELPER = os.path.realpath(__file__)


def fail(msg, code=1):
    print(f"firewall: {msg}", file=sys.stderr)
    sys.exit(code)


def log(msg):
    syslog.openlog("lpl-firewall")
    syslog.syslog(msg)


def need_root():
    if os.geteuid() != 0:
        fail("run as root")


def nft(*args, text=None):
    try:
        return subprocess.run([NFT, *args], input=text, capture_output=True, text=True)
    except FileNotFoundError:
        fail("nftables is not installed (as root: apt install nftables)")


def kernel_state():
    """What is loaded now, asked from the kernel (root)."""
    r = nft("-s", "list", "table", *TABLE) if os.path.exists(NFT) else None
    if r is None or r.returncode != 0:
        return {"loaded": False, "checksum": None}
    return {"loaded": True, "checksum": "sha256:" + hashlib.sha256(r.stdout.encode()).hexdigest()}


def record():
    need_root()
    tmp = f"{RECORD}.{os.getpid()}"
    with open(tmp, "w") as f:
        os.fchmod(f.fileno(), 0o644)
        json.dump(kernel_state(), f)
        f.write("\n")
    os.replace(tmp, RECORD)


def status():
    if os.geteuid() == 0:
        state, source = kernel_state(), "kernel"
    else:
        source = "record"
        try:
            with open(RECORD) as f:
                state = json.load(f)
        except (OSError, ValueError):
            state = {}
    enabled = subprocess.run(["systemctl", "is-enabled", "--quiet", SERVICE]).returncode == 0
    return {"loaded": state.get("loaded") is True, "checksum": state.get("checksum"),
            "enabled": enabled, "source": source}


@contextlib.contextmanager
def locked():
    """One at a time: try, confirm and the timer's revert."""
    os.makedirs(RUN, mode=0o700, exist_ok=True)
    with open(f"{RUN}/lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def pending():
    try:
        with open(PENDING) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def trial(seconds):
    need_root()
    rules = sys.stdin.read(262144)
    if not rules.strip():
        fail("no rules on stdin; nothing changed")
    with locked():
        if pending():
            fail("another trial is waiting to be confirmed or undone; nothing changed")
        candidate, previous = f"{RUN}/candidate.nft", f"{RUN}/previous.nft"
        with open(candidate, "w") as f:
            f.write(rules)
        r = nft("-c", "-f", candidate)
        if r.returncode != 0:
            fail(f"nft -c refuses the rules; nothing changed\n{r.stderr.rstrip()}")
        now = nft("list", "ruleset")
        if now.returncode != 0:
            fail(f"can't read the current rules; nothing changed\n{now.stderr.rstrip()}")
        with open(previous, "w") as f:
            f.write("flush ruleset\n" + now.stdout)
        r = nft("-c", "-f", previous)
        if r.returncode != 0:
            fail(f"the current rules can't be loaded back; nothing changed\n{r.stderr.rstrip()}")
        token = secrets.token_hex(8)
        unit = f"lpl-firewall-revert-{token}"
        with open(PENDING, "w") as f:
            json.dump({"token": token, "unit": unit}, f)
        # the way back is set up before anything changes, and doesn't depend on this
        # process or its SSH connection
        r = subprocess.run(["systemd-run", "--quiet", "--collect", f"--unit={unit}",
                            f"--on-active={seconds}s", "--timer-property=AccuracySec=500ms",
                            HELPER, "revert", token], capture_output=True, text=True)
        if r.returncode != 0:
            os.unlink(PENDING)
            fail(f"can't set the revert timer; nothing changed\n{r.stderr.rstrip()}")
        r = nft("-f", candidate)
        if r.returncode != 0:                      # atomic: the old rules are still there
            subprocess.run(["systemctl", "stop", "--quiet", f"{unit}.timer"])
            os.unlink(PENDING)
            fail(f"loading failed; nothing changed\n{r.stderr.rstrip()}")
        record()
        log(f"trial {token}: new rules loaded, undone in {seconds} s unless confirmed")
    print(token, flush=True)


def confirm(token):
    need_root()
    with locked():
        trial_ = pending()
        if not trial_ or trial_["token"] != token:
            fail("no such trial: the previous rules are back already")
        subprocess.run(["systemctl", "stop", "--quiet", f"{trial_['unit']}.timer"])
        with open(f"{RUN}/candidate.nft") as f:
            rules = f.read()
        tmp = f"{CONF}.lpl-new"
        with open(tmp, "w") as f:
            os.fchmod(f.fileno(), 0o644)
            f.write(rules)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, CONF)
        os.unlink(PENDING)
        log(f"trial {token}: confirmed, installed as {CONF}")
    for cmd in (["enable", "--quiet"], ["reload-or-restart"]):
        r = subprocess.run(["systemctl", *cmd, SERVICE], capture_output=True, text=True)
        if r.returncode != 0:
            fail(f"the rules are loaded and in {CONF}, but systemctl {cmd[0]} {SERVICE} "
                 f"failed\n{r.stderr.rstrip()}")
    os.sync()
    print("confirmed")


def revert(token):
    need_root()
    with locked():
        trial_ = pending()
        if not trial_ or trial_["token"] != token:
            return                                  # confirmed in the meantime
        r = nft("-f", f"{RUN}/previous.nft")
        if r.returncode != 0:                       # rather open than locked out
            nft("delete", "table", *TABLE)
            log(f"trial {token}: restoring failed, table removed: {r.stderr.strip()}")
        os.unlink(PENDING)
        record()
        log(f"trial {token}: not confirmed, previous rules restored")


def main(argv):
    cmd, args = (argv[0], argv[1:]) if argv else ("", [])
    if cmd == "status" and not args:
        print(json.dumps(status()))
    elif cmd == "record" and not args:
        record()
    elif cmd == "try" and len(args) <= 1:
        seconds = args[0] if args else "60"
        if not seconds.isdigit() or not 3 <= int(seconds) <= 600:
            fail("try [SECONDS]: 3 to 600")
        trial(int(seconds))
    elif cmd == "confirm" and len(args) == 1:
        confirm(args[0])
    elif cmd == "revert" and len(args) == 1:
        revert(args[0])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
