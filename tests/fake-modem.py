#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Stand-ins for a modem, run as root inside the VM by tests/modem.sh (no VM has one).

    fake-modem.py at   a fake AT modem on the abstract unix socket "abstract:lplport0",
                       for the REAL ModemManager in its test mode (a virtual "generic"
                       modem with one stored SMS, storages SM and ME). It can be enabled
                       and read; it can't connect. AT commands: /run/lpl-fake-at.log.
    fake-modem.py sms SENDER TEXT [REF PARTS PART]
                       an SMS arrives at that fake modem: stored in the storage it
                       receives into, announced with +CMTI (REF PARTS PART: one part of a
                       long message)
    fake-modem.py mm   a mock ModemManager on the system bus (the real one stopped), for
                       the bearer path: Connect makes a dummy link qmapmux0.0 with static
                       IPv4 and IPv6 settings, as a QMI modem does. Disconnect leaves the
                       link, so that the test sees what our cleanup does with it.
                       Control (interface lpl.test.Control on the manager object):
                       Set(name, value) with state | registration | fail | delay |
                       interface | retries (-1: not reported), and Drop(). The SIM's PIN: PIN below; SendPin
                       counts the attempts and takes `delay` seconds. Calls are logged to
                       /run/lpl-fake-mm.log, never with the PIN.
"""
import json
import select
import socket
import subprocess
import sys

# ---------- AT port ----------

AT_PORT, AT_CONTROL = "\0abstract:lplport0", "\0lpl-fake-at-control"
AT_LOG = "/run/lpl-fake-at.log"
# one stored SMS-DELIVER, GSM 7-bit, "Code 111111": (PDU, length without the SMSC byte)
AT_SMS = ("00040C913466103254760000622110210000400BC337B90C8AC562B1580C", 29)
AT_ANSWERS = {
    "AT+GCAP": "+GCAP: +CGSM",
    "AT+CGMI": "lpl-test",
    "AT+CGMM": "fake modem",
    "AT+CGMR": "1",
    "AT+CGSN": "000000000000000",
    "AT+CIMI": "001010000000000",
    "AT+CPIN?": "+CPIN: READY",
    "AT+CFUN?": "+CFUN: 1",
    "AT+CGDCONT=?": '+CGDCONT: (1-11),"IP",,,(0,1),(0,1)',
    "AT+CGDCONT?": "",
    "AT+CSCS=?": '+CSCS: ("IRA","UCS2","GSM")',
    "AT+CSCS?": '+CSCS: "IRA"',
    "AT+CREG=?": "+CREG: (0-2)",
    "AT+CREG?": "+CREG: 2,1",
    "AT+CGREG=?": "+CGREG: (0-2)",
    "AT+CGREG?": "+CGREG: 2,1",
    "AT+COPS?": '+COPS: 0,2,"00101",2',
    "AT+CSQ": "+CSQ: 20,99",
    "AT+CNMI=?": "+CNMI: (0-2),(0-3),(0,2),(0-2),(0,1)",
    "AT+CPMS=?": '+CPMS: ("ME","SM"),("ME","SM"),("ME","SM")',
    "AT+CMGF=?": "+CMGF: (0,1)",
}
AT_OK = ("ATE", "ATV", "ATX", "AT&", "AT+CMEE=", "AT+CFUN=", "AT+CSCS=", "AT+CREG=",
         "AT+CGREG=", "AT+COPS=", "AT+CNMI=", "AT+CMGF=", "AT+CSCA", "AT+CGEREP=")


class Storage:
    """The modem's two SMS storages. Like many modems it starts with ME for everything."""

    def __init__(self):
        self.messages = {"SM": {0: AT_SMS}, "ME": {}}
        self.current = ["ME", "ME", "ME"]       # read from, write to, receive into

    def counts(self, names):
        return [f"{len(self.messages[n])},20" for n in names]

    def answer(self, command):
        """The reply to an SMS command, None if it isn't one."""
        name, _, value = command.partition("=")
        box = self.messages[self.current[0]]
        if command == "AT+CPMS?":
            return "+CPMS: " + ",".join(f'"{n}",{c}' for n, c in
                                        zip(self.current, self.counts(self.current)))
        if name == "AT+CPMS" and value != "?":
            wanted = [v.strip('"') for v in value.split(",") if v]
            self.current[:len(wanted)] = wanted
            return "+CPMS: " + ",".join(self.counts(self.current))
        if name == "AT+CMGL":
            return "\r\n".join(f"+CMGL: {i},1,,{n}\r\n{pdu}" for i, (pdu, n) in sorted(box.items()))
        if name == "AT+CMGR":
            if int(value) not in box:
                return None
            pdu, length = box[int(value)]
            return f"+CMGR: 0,,{length}\r\n{pdu}"
        if name == "AT+CMGD":
            box.pop(int(value.split(",")[0]), None)
            return ""
        return None

    def receive(self, sender, text, ref=None, parts=None, part=None):
        """Store an SMS-DELIVER in the receiving storage; returns (storage, index)."""
        digits = sender.lstrip("+")
        padded = digits + "F" * (len(digits) % 2)
        address = (f"{len(digits):02X}{'91' if sender.startswith('+') else '81'}"
                   + "".join(padded[i + 1] + padded[i] for i in range(0, len(padded), 2)))
        header = b"" if ref is None else bytes([5, 0, 3, ref, parts, part])
        data = header + text.encode("utf-16-be")
        # first octet (UDHI), sender, PID, DCS UCS2, timestamp 2026-12-01 12:00:00
        tpdu = (f"{'44' if header else '04'}{address}0008" + "62211021000040"
                + f"{len(data):02X}{data.hex().upper()}")
        storage = self.current[2]
        box = self.messages[storage]
        index = next(i for i in range(len(box) + 1) if i not in box)
        box[index] = ("00" + tpdu, len(tpdu) // 2)
        return storage, index


def at_answer(command, storage):
    if command in AT_ANSWERS:
        text = AT_ANSWERS[command]
    else:
        text = storage.answer(command) if command.startswith(("AT+CPMS", "AT+CMG")) else None
    if text is not None:
        return (f"\r\n{text}\r\n" if text else "") + "\r\nOK\r\n"
    if command == "AT" or command.startswith(AT_OK) and not command.endswith("?"):
        return "\r\nOK\r\n"
    return "\r\nERROR\r\n"


def listener(name):
    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(name)
    server.listen()
    return server


def at_port():
    server, control = listener(AT_PORT), listener(AT_CONTROL)
    storage, clients = Storage(), {}
    while True:
        for s in select.select([server, control, *clients], [], [])[0]:
            if s is server:
                clients[server.accept()[0]] = b""
                continue
            if s is control:                    # fake-modem.py sms: only root may
                with control.accept()[0] as c:
                    where, index = storage.receive(*json.loads(c.makefile().readline()))
                    for client in clients:
                        client.sendall(f'\r\n+CMTI: "{where}",{index}\r\n'.encode())
                    c.sendall(f"{where} {index}\n".encode())
                continue
            data = s.recv(4096)
            if not data:
                del clients[s]
                continue
            buffer = clients[s] + data
            while b"\r" in buffer:
                line, buffer = buffer.split(b"\r", 1)
                command = line.strip().decode(errors="replace")
                if command:
                    reply = at_answer(command, storage)
                    with open(AT_LOG, "a") as f:
                        f.write(f"{command}{' ERROR' if 'ERROR' in reply else ''}\n")
                    s.sendall(reply.encode())
            clients[s] = buffer


def send_sms(sender, text, *long):
    with socket.socket(socket.AF_UNIX) as s:
        s.connect(AT_CONTROL)
        s.sendall((json.dumps([sender, text, *map(int, long)]) + "\n").encode())
        print(s.makefile().readline().strip())


# ---------- mock ModemManager ----------

MM = "org.freedesktop.ModemManager1"
ROOT = "/org/freedesktop/ModemManager1"
MODEM, BEARER, SIM = f"{ROOT}/Modem/0", f"{ROOT}/Bearer/0", f"{ROOT}/SIM/0"
PIN = "73914628"
LOG = "/run/lpl-fake-mm.log"
XML = f"""<node>
 <interface name="org.freedesktop.DBus.ObjectManager">
  <method name="GetManagedObjects"><arg type="a{{oa{{sa{{sv}}}}}}" direction="out"/></method>
 </interface>
 <interface name="lpl.test.Control">
  <method name="Set"><arg type="s" direction="in"/><arg type="s" direction="in"/></method>
  <method name="Drop"/>
 </interface>
 <interface name="{MM}.Modem">
  <method name="Enable"><arg type="b" direction="in"/></method>
  <property name="State" type="i" access="read"/>
  <property name="Sim" type="o" access="read"/>
  <property name="StateFailedReason" type="u" access="read"/>
  <property name="UnlockRequired" type="u" access="read"/>
  <property name="UnlockRetries" type="a{{uu}}" access="read"/>
  <property name="SignalQuality" type="(ub)" access="read"/>
  <property name="AccessTechnologies" type="u" access="read"/>
  <property name="Manufacturer" type="s" access="read"/>
  <property name="Model" type="s" access="read"/>
 </interface>
 <interface name="{MM}.Modem.Modem3gpp">
  <property name="RegistrationState" type="u" access="read"/>
  <property name="OperatorName" type="s" access="read"/>
 </interface>
 <interface name="{MM}.Modem.Simple">
  <method name="Connect"><arg type="a{{sv}}" direction="in"/><arg type="o" direction="out"/></method>
  <method name="Disconnect"><arg type="o" direction="in"/></method>
 </interface>
 <interface name="{MM}.Sim">
  <method name="SendPin"><arg type="s" direction="in"/></method>
 </interface>
 <interface name="{MM}.Bearer">
  <property name="Connected" type="b" access="read"/>
  <property name="Interface" type="s" access="read"/>
  <property name="Ip4Config" type="a{{sv}}" access="read"/>
  <property name="Ip6Config" type="a{{sv}}" access="read"/>
 </interface>
</node>"""


def mock_mm():
    from gi.repository import Gio, GLib

    now = {"state": 3, "registration": 1, "fail": "", "delay": 0, "interface": "qmapmux0.0",
           "connected": False, "retries": 3, "mtu": 1430, "unlock": 1}
    pending = []                      # a delayed Connect: (timer, invocation)

    def note(text):
        with open(LOG, "a") as f:
            f.write(text + "\n")

    def ip_config(version):
        if version == 4:
            values = {"address": "10.99.0.2", "prefix": 30, "gateway": "10.99.0.1",
                      "dns1": "10.99.0.53", "dns2": "10.99.0.54"}
        else:
            values = {"address": "fd99::2", "prefix": 64, "gateway": "fd99::1",
                      "dns1": "fd99::53"}
        values |= {"method": 2, "mtu": now["mtu"]}
        return {k: GLib.Variant("u" if isinstance(v, int) else "s", v) for k, v in values.items()}

    def props(path, interface):
        values = {
            f"{MM}.Modem": {
                "State": ("i", now["state"]),
                "Sim": ("o", SIM),
                "StateFailedReason": ("u", 2 if now["state"] == -1 else 0),
                # 1 none, 2 sim-pin, 3 sim-pin2 (`unlock`: reported while not locked), 4 sim-puk
                "UnlockRequired": ("u", (2 if now["retries"] else 4) if now["state"] == 2
                                   else now["unlock"]),
                "UnlockRetries": ("a{uu}", {2: now["retries"], 4: 10} if now["retries"] >= 0 else {}),
                "SignalQuality": ("(ub)", (71, True)),
                "AccessTechnologies": ("u", 1 << 14),
                "Manufacturer": ("s", "lpl-test"), "Model": ("s", "mock modem")},
            f"{MM}.Modem.Modem3gpp": {
                "RegistrationState": ("u", now["registration"]),
                "OperatorName": ("s", "Test Net")},
            f"{MM}.Modem.Simple": {},
            f"{MM}.Sim": {},
            f"{MM}.Bearer": {
                "Connected": ("b", now["connected"]), "Interface": ("s", now["interface"]),
                "Ip4Config": ("a{sv}", ip_config(4)), "Ip6Config": ("a{sv}", ip_config(6))},
        }[interface]
        return {k: GLib.Variant(*v) for k, v in values.items()}

    bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)

    def changed(path, interface):
        bus.emit_signal(None, path, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                        GLib.Variant("(sa{sv}as)", (interface, props(path, interface), [])))

    def connect(args, invocation):
        pending.clear()
        if now["fail"]:
            now["state"] = 8
            invocation.return_dbus_error(f"{MM}.Error.MobileEquipment.Unknown", now["fail"])
        elif now["registration"] == 5 and not args.get("allow-roaming", True):
            now["state"] = 8
            invocation.return_dbus_error(f"{MM}.Error.Core.Unauthorized", "roaming not allowed")
        else:
            link = now["interface"]
            # as rmnet on the OnePlus 6: 1500 of the parent minus its 4-byte header
            subprocess.run(["ip", "link", "add", link, "mtu", "1496", "type", "dummy"],
                           capture_output=True)
            now.update(connected=True, state=11)
            changed(BEARER, f"{MM}.Bearer")
            invocation.return_value(GLib.Variant("(o)", (BEARER,)))
        return False

    def call(_bus, _sender, path, interface, method, parameters, invocation):
        args = parameters.unpack()
        if method == "GetManagedObjects":
            objects = {MODEM: {i: props(MODEM, i) for i in
                               (f"{MM}.Modem", f"{MM}.Modem.Modem3gpp", f"{MM}.Modem.Simple")}}
            invocation.return_value(GLib.Variant("(a{oa{sa{sv}}})", (objects,)))
            return
        if method == "Connect":
            note("Connect " + " ".join(f"{k}={v}" for k, v in sorted(args[0].items())))
            now["state"] = 10
            timer = GLib.timeout_add(int(float(now["delay"]) * 1000) + 10, connect, args[0], invocation)
            pending.append((timer, invocation))
            return
        if method == "Disconnect":
            note("Disconnect")
            while pending:                      # cancels a connect that is under way
                timer, waiting = pending.pop()
                GLib.source_remove(timer)
                waiting.return_dbus_error(f"{MM}.Error.Core.Cancelled", "cancelled")
            now.update(connected=False, state=8)
            changed(BEARER, f"{MM}.Bearer")
        elif method == "Enable":
            note(f"Enable {args[0]}")
            now["state"] = 8 if args[0] else 3
        elif method == "SendPin":
            right = args[0] == PIN
            note("SendPin " + ("right" if right else "wrong"))

            def answer():
                if right:
                    now.update(state=3, retries=3)
                else:
                    now["retries"] = max(0, now["retries"] - 1)
                changed(MODEM, f"{MM}.Modem")
                if right:
                    invocation.return_value(None)
                else:
                    invocation.return_dbus_error(
                        f"{MM}.Error.MobileEquipment.IncorrectPassword", "Incorrect password")
                return False
            GLib.timeout_add(int(float(now["delay"]) * 1000) + 10, answer)
            return
        elif method == "Drop":
            now.update(connected=False, state=8)
            changed(BEARER, f"{MM}.Bearer")
        elif method == "Set":
            name, value = args
            now[name] = int(value) if name in ("state", "registration", "retries", "mtu", "unlock") else value
            changed(MODEM, f"{MM}.Modem")
            changed(MODEM, f"{MM}.Modem.Modem3gpp")
        invocation.return_value(None)

    def get(_bus, _sender, path, interface, name):
        return props(path, interface)[name]

    node = Gio.DBusNodeInfo.new_for_xml(XML)
    where = {ROOT: ("org.freedesktop.DBus.ObjectManager", "lpl.test.Control"),
             MODEM: (f"{MM}.Modem", f"{MM}.Modem.Modem3gpp", f"{MM}.Modem.Simple"),
             BEARER: (f"{MM}.Bearer",), SIM: (f"{MM}.Sim",)}
    for path, interfaces in where.items():
        for interface in interfaces:
            bus.register_object(path, node.lookup_interface(interface), call, get, None)
    loop = GLib.MainLoop()
    Gio.bus_own_name_on_connection(bus, MM, Gio.BusNameOwnerFlags.NONE,
                                   lambda *_: note("owner"), lambda *_: sys.exit("name lost"))
    loop.run()


if __name__ == "__main__":
    if sys.argv[1:] == ["at"]:
        at_port()
    elif sys.argv[1:2] == ["sms"] and len(sys.argv) in (4, 7):
        send_sms(*sys.argv[2:])
    elif sys.argv[1:] == ["mm"]:
        mock_mm()
    else:
        sys.exit(__doc__)
