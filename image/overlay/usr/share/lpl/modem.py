#!/usr/bin/python3 -I
# SPDX-License-Identifier: GPL-3.0-or-later
"""Everything that changes the modem or the mobile network (ADR 0023). Runs as root.

For phone, through sudo without a password (sudoers.d/50-lpl allows exactly these);
`phonectl data`, `phonectl sim unlock` and the SMS watcher are the way to call them:

    modem.py data on|off      connect / disconnect mobile data
    modem.py roaming on|off   may data be used while roaming (default off)
    modem.py apn NAME         the access point name to connect with
    modem.py sms delete ID    delete the modem's copy of an SMS (ModemManager's number);
                              `phonectl sms watch` does it once the message is saved
    modem.py sim unlock       one attempt with the PIN on stdin (never in the arguments:
                              ps and sudo's log would show it); never tried again here,
                              and only with 2 or more attempts left: never the last one

For systemd only:

    modem.py boot             lpl-modem-enable.service: enable the modem, once, and have
                              SMS stored on the SIM
    modem.py run              lpl-mobile-data.service: connect, set up the link, watch
    modem.py cleanup          its ExecStopPost: disconnect, take the settings off

Data is on exactly while lpl-mobile-data.service runs. Never without the firewall (ADR
0024): `data on` and the service ask the kernel for table inet lpl, and the service ends
when it is gone. When the connection drops it connects again (RETRY_WAITS) until it is
back or data is switched off; it ends when roaming starts with data roaming off. The
link gets ModemManager's static address, MTU and DNS and a default route with metric
2048, so Wi-Fi (iwd, 300) and wired links (networkd, 1024) win; it is a DNS default
route only while no other link has a better default route.

Settings: /var/lib/lpl/modem.conf (root's; apn=, roaming=). State of the connection:
/run/lpl-mobile-data.json (anyone may read; `phonectl data status`). Reading the modem:
D-Bus, as phone, without this helper (dbus-1/system.d/lpl-modemmanager.conf).
Exit: 0 done, 1 failed, 2 bad arguments or PIN, 3 refused (no firewall, no APN, no usable
modem, nothing to unlock or delete), 4 wrong PIN.
"""
import contextlib
import fcntl
import ipaddress
import json
import os
import re
import signal
import socket
import subprocess
import sys
import syslog
import time

from gi.repository import Gio, GLib

CONF = "/var/lib/lpl/modem.conf"
STATE = "/run/lpl-mobile-data.json"
LOCK = "/run/lpl-modem.lock"
UNIT = "lpl-mobile-data.service"
NFT = "/usr/sbin/nft"
IP = "/usr/sbin/ip"
IP_ALT = "/usr/bin/ip"
RESOLVECTL = "/usr/bin/resolvectl"
SYSTEMCTL = "/usr/bin/systemctl"

MM = "org.freedesktop.ModemManager1"
MM_PATH = "/org/freedesktop/ModemManager1"
MODEM = f"{MM}.Modem"
MODEM_3GPP = f"{MODEM}.Modem3gpp"
SIMPLE = f"{MODEM}.Simple"
MESSAGING = f"{MODEM}.Messaging"
SIM = f"{MM}.Sim"
BEARER = f"{MM}.Bearer"

# MMModemState, MMModemStateFailedReason, MMModemLock, MMModem3gppRegistrationState,
# MMBearerIpMethod, MMBearerIpFamily, MMSmsStorage
STATE_FAILED, STATE_LOCKED, STATE_DISABLED = -1, 2, 3
FAILED_REASONS = {2: "no SIM", 3: "SIM error", 5: "eSIM without a profile"}
ROAMING_STATES = {5, 7, 10}
IP_STATIC = 2
IPV4V6 = 4
LOCK_PIN, LOCK_PUK = 2, 4
STORAGE_SIM = 1
PIN_RE = re.compile(r"[0-9]{4,8}")         # 3GPP TS 31.101

# APN: letters, digits, dot, hyphen, underscore (3GPP TS 23.003 allows no underscore;
# some carriers use one). No comma or "=": never part of a ModemManager option list.
APN_RE = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,99}")
METRIC = 2048                      # below Wi-Fi (iwd, 300) and wired (networkd, 1024)
IFACE_RE = re.compile(r"[a-z][a-z0-9_.-]{0,14}")
# Names the firewall lets SSH in on (/etc/nftables.conf): a mobile link is never one.
LOCAL_IFACES = re.compile(r"lo|(usb|wlan|en|eth).*")
RECHECK_S = 30                     # the watcher also looks without any event
# After a drop, while data stays on: seconds before each try to connect again (the last
# one repeats). The network detaches the phone now and then (seen on the OnePlus 6:
# detach-with-reattach-lte-nw-detach, several times a day).
RETRY_WAITS = (5, 15, 30, 60, 120)


class Refused(Exception):
    """A precondition is missing (exit 3)."""


class Failed(Exception):
    """Something didn't work (exit 1)."""


def log(msg):
    """To the journal (tag lpl-modem)."""
    syslog.openlog("lpl-modem")
    syslog.syslog(msg)


# ---------- settings and state ----------

def settings():
    conf = {"apn": "", "roaming": "no"}
    try:
        with open(CONF) as f:
            for line in f:
                key, sep, value = line.strip().partition("=")
                if sep and key in conf:
                    conf[key] = value
    except FileNotFoundError:
        pass
    if not APN_RE.fullmatch(conf["apn"]):
        conf["apn"] = ""
    conf["roaming"] = "yes" if conf["roaming"] == "yes" else "no"
    return conf


def write_file(path, text):
    tmp = f"{path}.{os.getpid()}"
    with open(tmp, "w") as f:
        os.fchmod(f.fileno(), 0o644)
        f.write(text)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, path)


def save_settings(conf):
    os.makedirs(os.path.dirname(CONF), mode=0o755, exist_ok=True)
    write_file(CONF, "# written by /usr/share/lpl/modem.py (phonectl data apn | roaming)\n"
               + "".join(f"{k}={v}\n" for k, v in conf.items()))


def state():
    try:
        with open(STATE) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def save_state(st):
    write_file(STATE, json.dumps(st) + "\n")


def forget_state():
    with contextlib.suppress(FileNotFoundError):
        os.unlink(STATE)


@contextlib.contextmanager
def locked():
    """One change at a time (data off doesn't wait: it must be able to stop a connect)."""
    with open(LOCK, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


# ---------- commands ----------

def run_cmd(*cmd, timeout=20):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as e:
        return subprocess.CompletedProcess(cmd, 127, "", str(e))


def must(*cmd):
    r = run_cmd(*cmd)
    if r.returncode != 0:
        raise Failed(f"{' '.join(cmd)}: {r.stderr.strip() or r.returncode}")
    return r


def ip(*args):
    return (IP if os.path.exists(IP) else IP_ALT, *args)


def unit_state():
    return run_cmd(SYSTEMCTL, "is-active", UNIT).stdout.strip()


def systemctl(*args):
    return run_cmd(SYSTEMCTL, *args, timeout=250)


# ---------- the firewall ----------

def firewall_loaded():
    """Asked from the kernel: table inet lpl with an input chain that drops by default."""
    r = run_cmd(NFT, "-j", "list", "table", "inet", "lpl")
    if r.returncode != 0:
        return False
    try:
        items = json.loads(r.stdout)["nftables"]
    except (ValueError, KeyError):
        return False
    return any(c.get("hook") == "input" and c.get("policy") == "drop"
               for c in (i.get("chain", {}) for i in items))


def need_firewall():
    if not firewall_loaded():
        raise Refused("the firewall isn't loaded (table inet lpl), so no mobile data "
                      "(phonectl firewall status; as root: systemctl start nftables)")


# ---------- ModemManager ----------

def mm_call(path, iface, method, args=None, timeout=30):
    try:
        bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
        r = bus.call_sync(MM, path, iface, method, args, None, Gio.DBusCallFlags.NONE,
                          int(timeout * 1000), None)
    except GLib.Error as e:
        text = re.sub(r"^GDBus\.Error:([\w.]+): ", r"\1: ", e.message)
        raise Failed(text.removeprefix(f"{MM}.Error.")) from None
    return r.unpack()


def properties(path, iface):
    return mm_call(path, "org.freedesktop.DBus.Properties", "GetAll",
                   GLib.Variant("(s)", (iface,)))[0]


def modems():
    objects = mm_call(MM_PATH, "org.freedesktop.DBus.ObjectManager", "GetManagedObjects")[0]
    return [(path, ifaces) for path, ifaces in sorted(objects.items()) if MODEM in ifaces]


def usable_modem():
    """(path, interfaces) of the modem, or Refused saying why there is none to use."""
    try:
        found = modems()
    except Failed as e:
        raise Refused(f"ModemManager doesn't answer ({e})") from None
    if not found:
        raise Refused("no modem")
    path, ifaces = found[0]
    modem = ifaces[MODEM]
    if modem.get("State") == STATE_FAILED:
        reason = FAILED_REASONS.get(modem.get("StateFailedReason"), "unknown reason")
        raise Refused(f"the modem can't be used: {reason}")
    if modem.get("State") == STATE_LOCKED:
        raise Refused("the SIM is locked (PIN)")
    return path, ifaces


def prefer_sim_storage(path):
    """Have SMS stored on the SIM where ModemManager lets us choose: the modem's own
    storage probably doesn't survive a reboot with `rmtfs -r` (ADR 0023). Never fatal."""
    try:
        messaging = properties(path, MESSAGING)
        if STORAGE_SIM not in messaging.get("SupportedStorages", []):
            boot_log("SMS storage: the modem offers no SIM storage")
        elif messaging.get("DefaultStorage") != STORAGE_SIM:
            mm_call(path, MESSAGING, "SetDefaultStorage", GLib.Variant("(u)", (STORAGE_SIM,)))
            boot_log("new SMS are stored on the SIM")
    except Failed as e:
        boot_log(f"SMS storage stays the modem's choice: {e}")


def check_roaming(ifaces, conf):
    if (conf["roaming"] != "yes"
            and ifaces.get(MODEM_3GPP, {}).get("RegistrationState") in ROAMING_STATES):
        raise Refused("roaming, and data roaming is off (phonectl data roaming on)")


def enable(path):
    mm_call(path, MODEM, "Enable", GLib.Variant("(b)", (True,)), timeout=60)


def connect(path, conf):
    """Simple.Connect: enables and registers if needed. Returns the bearer's path."""
    args = {"apn": GLib.Variant("s", conf["apn"]),
            # ModemManager's default is yes
            "allow-roaming": GLib.Variant("b", conf["roaming"] == "yes"),
            "ip-type": GLib.Variant("u", IPV4V6)}
    return mm_call(path, SIMPLE, "Connect", GLib.Variant("(a{sv})", (args,)), timeout=120)[0]


def disconnect_all():
    try:
        found = modems()
    except Failed:
        return
    for path, ifaces in found:
        if ifaces[MODEM].get("State", 0) <= STATE_DISABLED:    # nothing can be connected
            continue
        try:
            mm_call(path, SIMPLE, "Disconnect", GLib.Variant("(o)", ("/",)), timeout=30)
        except Failed as e:
            log(f"disconnect: {e}")


# ---------- the link ----------

def link_settings(bearer):
    """The checked settings of a connected bearer: what comes from the modem (and so from
    the network) goes into commands only after this."""
    iface = bearer.get("Interface", "")
    if not IFACE_RE.fullmatch(iface) or LOCAL_IFACES.fullmatch(iface):
        raise Failed(f"unexpected interface name from the modem: {iface!r}")
    families, dns, mtus = [], [], []
    for version, key in ((4, "Ip4Config"), (6, "Ip6Config")):
        conf = bearer.get(key) or {}
        if conf.get("method") != IP_STATIC or "address" not in conf:
            continue
        try:
            address = ipaddress.ip_address(conf["address"])
            gateway = ipaddress.ip_address(conf["gateway"]) if conf.get("gateway") else None
            servers = [ipaddress.ip_address(conf[k]) for k in ("dns1", "dns2", "dns3")
                       if conf.get(k)]
        except ValueError as e:
            raise Failed(f"odd IPv{version} settings from the modem: {e}") from None
        prefix = int(conf.get("prefix", address.max_prefixlen))
        if (address.version != version or not 0 < prefix <= address.max_prefixlen
                or (gateway and gateway.version != version)):
            raise Failed(f"odd IPv{version} settings from the modem")
        families.append({"version": version, "address": f"{address}/{prefix}",
                         "gateway": str(gateway) if gateway and not gateway.is_unspecified else None})
        # a link-local DNS server needs the interface; resolved takes it per link anyway
        dns += [str(s) for s in servers if not s.is_unspecified]
        if conf.get("mtu"):
            mtus.append(int(conf["mtu"]))
    if not families:
        raise Failed("the connection has no static address (other methods aren't supported)")
    mtu = min(mtus) if mtus else None
    if mtu is not None and not 576 <= mtu <= 65535:
        mtu = None
    return {"interface": iface, "families": families, "dns": dns, "mtu": mtu}


def better_default_route(iface):
    """Is there a default route on another link that beats the mobile one (Wi-Fi)?"""
    for family in ("-4", "-6"):
        r = run_cmd(*ip("-j", family, "route", "show", "default"))
        try:
            routes = json.loads(r.stdout or "[]")
        except ValueError:
            continue
        for route in routes:
            if (route.get("dev") not in (None, iface) and route.get("metric", 0) < METRIC
                    and "linkdown" not in route.get("flags", [])):
                return True
    return False


def set_dns_default(iface, on):
    must(RESOLVECTL, "default-route", iface, "yes" if on else "no")


def apply(link):
    iface = link["interface"]
    # Never above what the kernel made the link with: rmnet takes its header off the
    # parent's MTU (1496 under rmnet_ipa0's 1500 on the OnePlus 6) and refuses more,
    # while the network reports 1500.
    try:
        with open(f"/sys/class/net/{iface}/mtu") as f:
            current = int(f.read())
    except (OSError, ValueError):
        current = None
    want = link["mtu"]
    if want and current and want > current:
        log(f"{iface}: keeping MTU {current} (the network says {want})")
        want = None
    mtu = ["mtu", str(want)] if want else []
    link["mtu"] = want or current             # what the link really has (data status)
    # static settings from the modem only: no second set from router advertisements
    with contextlib.suppress(OSError):
        with open(f"/proc/sys/net/ipv6/conf/{iface}/accept_ra", "w") as f:
            f.write("0\n")
    must(*ip("link", "set", "dev", iface, *mtu, "up"))
    for fam in link["families"]:
        nodad = ["nodad"] if fam["version"] == 6 else []
        must(*ip(f"-{fam['version']}", "addr", "replace", fam["address"], "dev", iface, *nodad))
    for fam in link["families"]:
        # onlink: the gateway of a point-to-point link needn't be inside the prefix
        via = ["via", fam["gateway"]] if fam["gateway"] else []
        onlink = ["onlink"] if fam["gateway"] else []
        must(*ip(f"-{fam['version']}", "route", "replace", "default", *via, "dev", iface,
                 "metric", str(METRIC), *onlink))
    # the default-route setting first: DNS servers never count for more than they should
    link["dns_default"] = not better_default_route(iface)
    set_dns_default(iface, link["dns_default"])
    if link["dns"]:
        must(RESOLVECTL, "dns", iface, *link["dns"])


def unapply(iface):
    """Take our settings off a link (ModemManager may have removed it already)."""
    if (not isinstance(iface, str) or not IFACE_RE.fullmatch(iface)
            or LOCAL_IFACES.fullmatch(iface) or not os.path.exists(f"/sys/class/net/{iface}")):
        return
    run_cmd(RESOLVECTL, "revert", iface)
    run_cmd(*ip("addr", "flush", "dev", iface))       # takes the routes along
    run_cmd(*ip("link", "set", "dev", iface, "down"))


# ---------- the service ----------

def notify_ready():
    address = os.environ.get("NOTIFY_SOCKET")
    if address:
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as s:
            s.sendto(b"READY=1", "\0" + address[1:] if address[0] == "@" else address)


# The reason for a stop (SIGTERM). The unit's KillMode=mixed signals this process only, so
# the monitors (Watch.monitor) don't die first; they end in Watch.run's finally.
STOPPED = "the service was stopped (data off, the firewall stopped, or a shutdown)"


class Watch:
    """While data is on: DNS follows Wi-Fi; end when the connection or a precondition is
    gone. Looks after network, nftables and ModemManager events, and every RECHECK_S."""

    def __init__(self, modem, bearer, st):
        self.modem, self.bearer, self.st = modem, bearer, st
        self.loop = GLib.MainLoop()
        self.pending = False
        self.ended = None
        self.monitors = []
        self.sources, self.subscriptions = [], []

    def end(self, reason):
        if self.ended is None:
            self.ended = reason
        self.loop.quit()

    def soon(self, *_):
        if not self.pending:
            self.pending = True
            GLib.timeout_add(300, self.check)

    def check(self):
        self.pending = False
        if self.ended is not None:
            return False
        try:
            self.look()
        except Failed as e:
            self.end(str(e))
        return False

    def look(self):
        iface = self.st["interface"]
        if not firewall_loaded():
            raise Failed("the firewall isn't loaded any more")
        try:
            bearer = properties(self.bearer, BEARER)
            modem = properties(self.modem, MODEM_3GPP) if settings()["roaming"] != "yes" else {}
        except Failed:
            raise Failed("the connection dropped (the modem or ModemManager went away)") from None
        if not bearer.get("Connected") or bearer.get("Interface") != iface \
                or not os.path.exists(f"/sys/class/net/{iface}"):
            raise Failed("the connection dropped")
        if modem.get("RegistrationState") in ROAMING_STATES:
            raise Failed("roaming started, and data roaming is off")
        want = not better_default_route(iface)
        if want != self.st["dns_default"]:
            set_dns_default(iface, want)
            self.st["dns_default"] = want
            save_state(self.st)
            log(f"{iface}: DNS default route {'on (no better link)' if want else 'off (another link is preferred)'}")

    def monitor(self, *cmd):
        p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        os.set_blocking(p.stdout.fileno(), False)

        def readable(fd, condition):
            if condition & GLib.IOCondition.IN and os.read(fd, 65536):
                self.soon()
                return True
            # not by a stop (KillMode=mixed): something is wrong (nft's kept as a stop)
            self.end(STOPPED if cmd[0] == NFT else f"{os.path.basename(cmd[0])} monitor stopped")
            return False
        self.sources.append(GLib.io_add_watch(p.stdout.fileno(), GLib.PRIORITY_DEFAULT,
                                              GLib.IOCondition.IN | GLib.IOCondition.HUP, readable))
        self.monitors.append(p)

    def run(self):
        bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
        self.subscriptions = [
            bus.signal_subscribe(MM, None, None, None, None, Gio.DBusSignalFlags.NONE, self.soon),
            bus.signal_subscribe("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged",
                                 None, MM, Gio.DBusSignalFlags.NONE, self.soon)]
        self.monitor(*ip("-o", "monitor", "link", "address", "route"))
        self.monitor(NFT, "monitor")

        def stop():
            self.end(STOPPED)
            return False
        self.sources.append(GLib.unix_signal_add(GLib.PRIORITY_HIGH, signal.SIGTERM, stop))
        self.sources.append(GLib.timeout_add_seconds(RECHECK_S, lambda: self.check() or True))
        self.soon()                       # whatever changed while we were setting up
        notify_ready()
        try:
            self.loop.run()
        finally:
            for sub in self.subscriptions:
                bus.signal_unsubscribe(sub)
            for source in self.sources:
                GLib.source_remove(source)
            signal.signal(signal.SIGTERM, signal.SIG_DFL)   # a stop while reconnecting
            for p in self.monitors:
                p.kill()
                p.wait()
        return self.ended


def establish(path, conf, st):
    """Connect and set up the link: (bearer, state). st learns the interface as soon as it
    is known, so that cleanup can take the settings off whatever happens next."""
    bearer = connect(path, conf)
    link = link_settings(properties(bearer, BEARER))
    st["interface"] = link["interface"]
    save_state(st)
    need_firewall()
    apply(link)
    st = {"interface": link["interface"], "bearer": bearer, "apn": conf["apn"],
          "roaming_allowed": conf["roaming"] == "yes",
          "addresses": [f["address"] for f in link["families"]], "dns": link["dns"],
          "mtu": link["mtu"], "dns_default": link["dns_default"],
          "since": int(time.time()), "reconnects": st.get("reconnects", 0)}
    save_state(st)
    return bearer, st


def reconnect(dropped, st):
    """The connection dropped while data is on: take the dead link's settings off, then
    connect again, waiting RETRY_WAITS between tries. (modem, bearer, state) once back;
    a string (why data ends) if it mustn't: no firewall, no APN, roaming with roaming off.
    A stop (data off) meanwhile kills the process: SIGTERM is the default again."""
    disconnect_all()
    unapply(st.get("interface"))
    count = st.get("reconnects", 0) + 1
    tries = 0
    while True:
        wait = RETRY_WAITS[min(tries, len(RETRY_WAITS) - 1)]
        st = {"interface": None, "reconnecting": dropped, "tries": tries, "reconnects": count,
              "next_try": int(time.time()) + wait}
        save_state(st)
        time.sleep(wait)
        tries += 1
        conf = settings()
        if not firewall_loaded():
            return "the firewall isn't loaded any more"
        if not conf["apn"]:
            return "no APN set (phonectl data apn NAME)"
        try:
            path, ifaces = usable_modem()
            check_roaming(ifaces, conf)
        except Refused as e:
            if "roaming" in str(e):
                return "roaming started, and data roaming is off"
            log(f"reconnect, try {tries}: {e}")         # no modem yet, SIM locked, ...
            continue
        st["next_try"] = None
        try:
            bearer, st = establish(path, conf, st)
        except (Refused, Failed) as e:                  # Refused: the firewall went
            disconnect_all()
            unapply(st.get("interface"))
            if isinstance(e, Refused):
                return str(e)
            log(f"reconnect, try {tries}: {e}")
            continue
        log(f"data on again after {tries} {'try' if tries == 1 else 'tries'}: "
            f"{st['interface']}, apn {conf['apn']}")
        return path, bearer, st


def service_run():
    conf = settings()
    st = {"interface": None}
    try:
        need_firewall()
        if not conf["apn"]:
            raise Refused("no APN set (phonectl data apn NAME)")
        path, ifaces = usable_modem()
        check_roaming(ifaces, conf)
        save_state(st)
        bearer, st = establish(path, conf, st)
    except (Refused, Failed) as e:
        st["error"] = str(e)
        save_state(st)
        log(f"data on failed: {e}")
        return 3 if isinstance(e, Refused) else 1
    log(f"data on: {st['interface']}, apn {conf['apn']}")
    while True:
        reason = Watch(path, bearer, st).run()
        if not (reason or "").startswith("the connection dropped"):
            break
        log(f"data dropped ({reason}): reconnecting")
        again = reconnect(reason, st)
        if isinstance(again, str):
            reason, st = again, {"interface": None}
            break
        path, bearer, st = again
    st["ended"] = reason
    save_state(st)
    log(f"data ends: {reason}")
    return 0


def cleanup():
    """Disconnect and take the settings off; keeps why it ended, for data status."""
    st = state()
    disconnect_all()
    unapply(st.get("interface"))
    left = {k: st[k] for k in ("error", "ended") if st.get(k)}
    if not left and st.get("reconnecting"):          # stopped while reconnecting
        left = {"ended": STOPPED}
    if not left and os.environ.get("SERVICE_RESULT") not in (None, "success"):
        left = {"ended": f"the service failed (journalctl -u {UNIT})"}
    if left:
        save_state(left)
    else:
        forget_state()


# ---------- the commands phone may run ----------

def start():
    """Start the service and report: data is on, or why not."""
    r = systemctl("start", UNIT)
    if r.returncode == 0 and unit_state() == "active":
        st = state()
        print(f"mobile data on ({st.get('interface')}: {', '.join(st.get('addresses', []))})")
        return 0
    st = state()
    systemctl("reset-failed", UNIT)
    reason = st.get("error") or st.get("ended") or r.stderr.strip() or "stopped"
    print(f"modem: mobile data is off: {reason}", file=sys.stderr)
    return 1


def data_on():
    with locked():
        if unit_state() == "active":
            print("mobile data is on already" + (": reconnecting after a drop"
                                                  if state().get("reconnecting") else ""))
            return 0
        need_firewall()
        conf = settings()
        if not conf["apn"]:
            raise Refused("no APN set (phonectl data apn NAME)")
        check_roaming(usable_modem()[1], conf)
        forget_state()
        return start()


def data_off():
    systemctl("stop", UNIT)             # its ExecStopPost cleans up
    cleanup()                           # also what a connection made by hand left
    systemctl("reset-failed", UNIT)
    forget_state()
    if unit_state() == "active":
        raise Failed("the service is still running")
    print("mobile data off")
    return 0


def change(key, value):
    with locked():
        conf = settings()
        changed = conf[key] != value
        conf[key] = value
        save_settings(conf)
        log(f"{key} set to {value}")
        # a running connection was made with the old settings
        if changed and unit_state() == "active":
            print("reconnecting with the new setting")
            systemctl("stop", UNIT)
            forget_state()
            return start()
    return 0


# ---------- SMS and SIM ----------

def sms_delete(number):
    path = f"{MM_PATH}/SMS/{number}"
    with locked():
        try:
            for modem, ifaces in modems():
                if MESSAGING in ifaces and path in mm_call(modem, MESSAGING, "List")[0]:
                    mm_call(modem, MESSAGING, "Delete", GLib.Variant("(o)", (path,)), timeout=60)
                    log(f"SMS {number} deleted")
                    print(f"SMS {number} deleted")
                    return 0
        except Failed as e:
            raise Failed(f"SMS {number} not deleted: {e}") from None
    raise Refused(f"no SMS {number} on the modem")


def attempts_left(modem):
    return (modem.get("UnlockRetries") or {}).get(LOCK_PIN)


def locked_sim():
    """(modem path, its properties) of a SIM that asks for its PIN, or Refused."""
    try:
        found = modems()
    except Failed as e:
        raise Refused(f"ModemManager doesn't answer ({e})") from None
    if not found:
        raise Refused("no modem")
    path, modem = found[0][0], found[0][1][MODEM]
    lock = modem.get("UnlockRequired")
    if modem.get("State") == STATE_LOCKED and lock == LOCK_PUK:
        raise Refused("the SIM asks for the PUK, which this phone doesn't enter: put it in "
                      "another phone")
    if modem.get("State") != STATE_LOCKED or lock != LOCK_PIN:
        raise Refused("the SIM doesn't ask for a PIN: nothing to unlock")
    # never the last attempt: a wrong PIN there locks the SIM to its PUK
    left = attempts_left(modem)
    if left is None:
        raise Refused("the modem doesn't say how many tries are left: unlock it in another "
                      "phone")
    if left == 0:
        raise Refused("no PIN attempts left")
    if left == 1:
        raise Refused("one try left: unlock it in another phone")
    return path, modem


def sim_unlock(pin):
    """One attempt with this PIN. Whatever happens, it is never sent a second time."""
    if not PIN_RE.fullmatch(pin):
        print("modem: a SIM PIN has 4 to 8 digits; nothing was sent", file=sys.stderr)
        return 2
    with locked():
        path, modem = locked_sim()
        sim = modem.get("Sim", "/")
        if sim == "/":
            raise Refused("no SIM")
        try:
            mm_call(sim, SIM, "SendPin", GLib.Variant("(s)", (pin,)), timeout=60)
        except Failed as e:
            error = str(e).replace(pin, "(PIN)")
            wrong = "IncorrectPassword" in error
            log("SIM unlock: wrong PIN" if wrong else f"SIM unlock failed: {error}")
            try:
                now = properties(path, MODEM)
            except Failed:
                now = {}
            if now.get("UnlockRequired") == LOCK_PUK:
                after = "the SIM now asks for the PUK (put it in another phone)"
            elif attempts_left(now) is not None:
                after = f"attempts left: {attempts_left(now)}"
            else:
                after = "attempts left: unknown"
            print(f"modem: {'wrong PIN' if wrong else f'unlock failed: {error}'}; {after}",
                  file=sys.stderr)
            return 4 if wrong else 1
        log("SIM unlocked")
        print("SIM unlocked")
        # ModemManager sets the modem up again; the boot-time enable passed it by
        for _ in range(40):
            try:
                if all(i[MODEM].get("State") != STATE_LOCKED for _, i in modems()):
                    break
            except Failed:
                pass
            time.sleep(0.5)
        systemctl("restart", "--no-block", "lpl-modem-enable.service")
    return 0


# ---------- enable at boot ----------

def boot_log(msg):
    log(msg)
    if "JOURNAL_STREAM" not in os.environ:       # run by hand
        print(msg)


def boot(wait=180):
    deadline = time.monotonic() + wait
    failures, why = 0, "no modem"
    while time.monotonic() < deadline:
        try:
            found = modems()
        except Failed as e:
            found, why = [], f"ModemManager doesn't answer ({e})"
        if found:
            path, ifaces = found[0]
            current = ifaces[MODEM].get("State")
            if current == STATE_FAILED:
                reason = FAILED_REASONS.get(ifaces[MODEM].get("StateFailedReason"), "unknown reason")
                boot_log(f"modem not enabled: it can't be used ({reason})")
                return 0
            if current == STATE_LOCKED:
                boot_log("modem not enabled: the SIM is locked")
                return 0
            if current == STATE_DISABLED:
                try:
                    enable(path)
                    boot_log("modem enabled")
                    prefer_sim_storage(path)
                    return 0
                except Failed as e:
                    failures += 1
                    boot_log(f"enabling the modem failed: {e}")
                    if failures == 3:
                        return 1
                    time.sleep(5)
            elif current is not None and current > STATE_DISABLED:
                boot_log("modem enabled already")
                prefer_sim_storage(path)
                return 0
            why = "the modem didn't finish starting"
        time.sleep(2)
    boot_log(f"nothing to enable: {why} after {wait} s")
    return 0


def main(argv):
    if os.geteuid() != 0:
        print("modem: run as root (phonectl data)", file=sys.stderr)
        return 2
    try:
        match argv:
            case ["data", "on"]:
                return data_on()
            case ["data", "off"]:
                return data_off()
            case ["roaming", ("on" | "off") as value]:
                result = change("roaming", "yes" if value == "on" else "no")
                print(f"data roaming {value}")
                return result
            case ["apn", name] if APN_RE.fullmatch(name):
                result = change("apn", name)
                print(f"APN: {name}")
                return result
            case ["sms", "delete", number] if re.fullmatch(r"[0-9]{1,9}", number):
                return sms_delete(int(number))
            case ["sim", "unlock"]:
                return sim_unlock(sys.stdin.readline(64).rstrip("\n"))
            case ["boot"]:
                return boot()
            case ["run"]:
                return service_run()
            case ["cleanup"]:
                cleanup()
                return 0
            case _:
                print("usage: modem.py data on|off | roaming on|off | apn NAME | sms delete ID"
                      " | sim unlock", file=sys.stderr)
                return 2
    except Refused as e:
        print(f"modem: {e}", file=sys.stderr)
        return 3
    except Failed as e:
        print(f"modem: {e}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
