#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Firewall check (ADR 0024), run INSIDE the VM as root (smoke.sh copies it in, with the
# OnePlus 6's 10-usb0.network): a veth pair into a network namespace, the VM's end named
# like each kind of interface, and connections made from the other end. A TCP or UDP
# probe is "dropped" (no answer: the firewall), "open", or "refused" (got through, but
# nothing listens). Last: a DHCP request to systemd-networkd's server on "usb0", as the
# laptop sends it. Prints PASS/FAIL lines; exit 1 if any check failed. Cleans up.
NS=lplfw PEER=fwpeer
USBNET=/tmp/lpl-10-usb0.network
FAILED=0
pass() { echo "PASS  firewall: $1"; }
fail() { echo "FAIL  firewall: $1"; FAILED=1; }
cleanup() {
  ip netns del $NS 2>/dev/null     # takes the veth pairs with it
  rm -f /run/systemd/network/00-lpl-fwtest.network /run/systemd/network/05-lpl-usbtest.network
  networkctl reload
  rm -f /tmp/lpl-fwprobe.py /tmp/lpl-dhcp.py
}
trap cleanup EXIT

cat > /tmp/lpl-fwprobe.py <<'PY'
import socket, sys
# arguments: tcp|udp:ADDRESS:PORT[:SOURCEPORT]  -> one word per argument
for arg in sys.argv[1:]:
    proto, rest = arg.split(":", 1)
    addr, rest = rest[1:].split("]", 1)
    ports = [int(p) for p in rest.strip(":").split(":")]
    family = socket.AF_INET6 if ":" in addr else socket.AF_INET
    s = socket.socket(family, socket.SOCK_STREAM if proto == "tcp" else socket.SOCK_DGRAM)
    s.settimeout(1.5)
    try:
        if len(ports) > 1:
            s.bind(("", ports[1]))
        s.connect((addr, ports[0]))
        if proto == "udp":
            s.send(b"x")
            s.recv(1)
        print("open", end=" ")
    except ConnectionRefusedError:
        print("refused", end=" ")
    except socket.timeout:
        print("dropped", end=" ")
    except OSError as e:
        print(f"error-{e.errno}", end=" ")
    s.close()
PY

# networkd would run DHCP on a veth named en*: leave the test's one alone
mkdir -p /run/systemd/network
printf '[Match]\nName=entest0\n\n[Link]\nUnmanaged=yes\n' > /run/systemd/network/00-lpl-fwtest.network
networkctl reload
ip netns add $NS || { fail "network namespace"; exit 1; }

link() {      # link NAME: veth pair NAME (here) <-> $PEER (namespace), both up
  ip link add "$1" type veth peer name $PEER netns $NS && ip link set "$1" up \
    && ip -n $NS link set $PEER up
}
# probe NAME WANT WHAT: TCP 22 (IPv4, IPv6), TCP 2223, UDP 67 (DHCP server), and a
# DHCP server's reply to our client (UDP 67 -> 68), from outside through interface NAME
probe() {
  local got
  link "$1" && ip addr add 10.77.0.1/24 dev "$1" && ip -6 addr add fd77::1/64 dev "$1" nodad \
    && ip -n $NS addr add 10.77.0.2/24 dev $PEER && ip -n $NS -6 addr add fd77::2/64 dev $PEER nodad \
    || { fail "set up $1"; return; }
  sleep 0.3
  got=$(ip netns exec $NS python3 /tmp/lpl-fwprobe.py 'tcp:[10.77.0.1]:22' 'tcp:[fd77::1]:22' \
        'tcp:[10.77.0.1]:2223' 'udp:[10.77.0.1]:67' 'udp:[10.77.0.1]:68:67')
  [ "${got% }" = "$2" ] && pass "$1: $3" || fail "$1: $3 (got: $got; want: $2)"
  ip link del "$1"
}
#                  22(v4)  22(v6)  2223    udp67   67->68
for name in qmapmux0.0 rmnet_data0 lplother0; do
  probe $name     "dropped dropped dropped dropped refused" "SSH and the rest dropped (like a mobile data link); DHCP replies get through"
done
for name in entest0 wlantest0; do
  probe $name     "open open dropped dropped refused" "SSH only"
done
probe usb0        "open open refused refused refused" "SSH, pairing (2223) and the DHCP server"

# The laptop on USB gets its address from networkd's DHCP server on usb0 (the OnePlus 6's
# own network file), through the firewall.
cp $USBNET /run/systemd/network/05-lpl-usbtest.network && chmod 0644 /run/systemd/network/05-lpl-usbtest.network \
  && networkctl reload && link usb0
cat > /tmp/lpl-dhcp.py <<'PY'
import os, socket, struct, sys, time
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_BROADCAST, 1)
s.setsockopt(socket.SOL_SOCKET, 25, sys.argv[1].encode())      # SO_BINDTODEVICE
s.bind(("0.0.0.0", 68))
mac = bytes.fromhex(sys.argv[2].replace(":", ""))
xid = os.urandom(4)
# DISCOVER, broadcast reply asked for
msg = (struct.pack("!BBBB4sHH16x", 1, 1, 6, 0, xid, 0, 0x8000) + mac.ljust(16, b"\0")
       + bytes(192) + bytes.fromhex("63825363") + bytes([53, 1, 1, 255]))
end = time.monotonic() + 10
while time.monotonic() < end:
    s.sendto(msg.ljust(300, b"\0"), ("255.255.255.255", 67))
    s.settimeout(1)
    try:
        data = s.recv(1500)
    except socket.timeout:
        continue
    if data[0] == 2 and data[4:8] == xid:
        print(socket.inet_ntoa(data[16:20]))
        sys.exit(0)
sys.exit("no DHCP offer")
PY
PEERMAC=$(ip -n $NS -j link show $PEER | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["address"])')
OFFER=$(ip netns exec $NS timeout 15 python3 /tmp/lpl-dhcp.py $PEER "$PEERMAC" 2>&1)
[[ $OFFER =~ ^10\.66\.0\.[2-9]$ ]] && pass "usb0: networkd's DHCP server answers ($OFFER)" \
  || fail "usb0: no DHCP offer from networkd ($OFFER; $(networkctl status usb0 2>&1 | head -8))"

exit $FAILED
