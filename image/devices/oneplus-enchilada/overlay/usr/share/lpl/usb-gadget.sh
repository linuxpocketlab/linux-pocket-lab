#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# USB gadget for SSH over USB (lpl-usb-gadget.service):   usb-gadget.sh start|stop|unplugged
# One CDC-ECM ethernet function: the phone side is usb0, which systemd-networkd sets to
# 10.66.0.1/24 and serves DHCP on (/etc/systemd/network/10-usb0.network). ECM works
# out of the box on Linux and macOS hosts. Same idea as Mobian's mobile-usb-gadget, but
# for networkd instead of NetworkManager (ADR 0013 trim: no NetworkManager).
# MAC addresses and the serial number derive from /etc/machine-id, so the host sees the
# same interface every time.
# The OnePlus 6 kernel also has the legacy gadget g_ether built in (CONFIG_USB_ETH=y),
# which takes the controller as soon as it appears; start releases it first.
# Tested in the VM by tests/usb-gadget.sh (dummy_hcd + g_ether).
# stop (the service's, at shutdown) leaves the gadget up while netconsole sends the
# kernel log over usb0 (dev images, netconsole.sh): else the last lines before a reboot
# are lost. Tested in the VM by tests/netconsole.sh.
set -eu
G=/sys/kernel/config/usb_gadget/lpl

start() {
  if [ -d "$G" ]; then
    [ -n "$(cat "$G/UDC")" ] && return 0    # already up
    stop                                    # left over from a failed start
  fi
  modprobe libcomposite 2>/dev/null || true
  # The USB controller (dwc3) may probe after this service starts: wait up to 20 s.
  i=0; UDC=
  while [ -z "$UDC" ] && [ $i -lt 40 ]; do
    UDC=$(ls /sys/class/udc 2>/dev/null | head -n1); [ -n "$UDC" ] || sleep 0.5; i=$((i + 1))
  done
  [ -n "$UDC" ] || { echo "usb-gadget: no USB device controller in /sys/class/udc" >&2; exit 1; }
  # Otherwise writing $G/UDC fails ("I/O error", OnePlus 6, 2026-11-28). Releasing it
  # also frees the interface name usb0.
  for d in /sys/bus/gadget/drivers/g_ether/gadget*; do
    [ -e "$d" ] || continue
    echo "${d##*/}" > /sys/bus/gadget/drivers/g_ether/unbind
    echo "usb-gadget: released ${d##*/} from the kernel's g_ether"
  done

  H=$(sha256sum /etc/machine-id | cut -c1-24)
  mac() { echo "02:$(echo "$1" | cut -c1-10 | sed 's/../&:/g; s/:$//')"; }   # local, unicast

  mkdir -p "$G/strings/0x409" "$G/configs/c.1/strings/0x409" "$G/functions/ecm.usb0"
  echo 0x1d6b > "$G/idVendor"            # Linux Foundation
  echo 0x0104 > "$G/idProduct"           # multifunction composite gadget
  echo "Linux Pocket Lab" > "$G/strings/0x409/manufacturer"
  echo "lpl $(hostname)" > "$G/strings/0x409/product"
  echo "$H" > "$G/strings/0x409/serialnumber"
  echo "$(mac "$H")" > "$G/functions/ecm.usb0/dev_addr"
  echo "$(mac "$(echo "$H" | cut -c11-)")" > "$G/functions/ecm.usb0/host_addr"
  echo "ECM" > "$G/configs/c.1/strings/0x409/configuration"
  ln -s "$G/functions/ecm.usb0" "$G/configs/c.1/"
  echo "$UDC" > "$G/UDC"
  echo "usb-gadget: ECM on $UDC, phone usb0 = $(cat "$G/functions/ecm.usb0/ifname" 2>/dev/null || echo usb0)"
}

# The controller isn't told when the cable goes (no VBUS or role-switch notice reaches
# dwc3 on the OnePlus 6): after an unplug the gadget stays "connected" (usb0 keeps its
# carrier) and dwc3 refuses every suspend ("failed to enable ep0out", -EAGAIN; seen
# 2026-12-03: a failed try every minute, the panel lit each time). Rebinding the UDC
# resets it. Run by udev when USB power goes away (90-lpl-usb-unplug.rules).
unplugged() {
  [ -d "$G" ] || return 0
  UDC=$(cat "$G/UDC")
  [ -n "$UDC" ] || return 0
  for s in /sys/class/power_supply/*; do
    [ "$(cat "$s/type" 2>/dev/null)" = USB ] && [ "$(cat "$s/online" 2>/dev/null)" = 1 ] && return 0
  done
  echo "" > "$G/UDC"
  echo "$UDC" > "$G/UDC"
  echo "usb-gadget: USB power gone, $UDC rebound"
}

stop() {
  [ -d "$G" ] || return 0
  echo "" > "$G/UDC" 2>/dev/null || true
  rm -f "$G/configs/c.1/ecm.usb0"
  for d in "$G/configs/c.1/strings/0x409" "$G/configs/c.1" "$G/functions/ecm.usb0" \
           "$G/strings/0x409" "$G"; do
    [ ! -d "$d" ] || rmdir "$d"
  done
}

# netconsole (dev images) sends over usb0: keep it for the kernel's last lines
netconsole_on() {
  [ "$(cat "${LPL_NETCONSOLE_CONFIGFS:-/sys/kernel/config/netconsole}/lpl/enabled" 2>/dev/null)" = 1 ]
}

case "${1:-}" in
  start) start ;;
  stop) if netconsole_on; then echo "usb-gadget: netconsole on: gadget left up"; else stop; fi ;;
  unplugged) unplugged ;;
  *) echo "usage: $0 start|stop|unplugged" >&2; exit 2 ;;
esac
