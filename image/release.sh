#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Release image (ADR 0022): run in the chroot as the last step of a target recipe that
# was built with release=yes (no SSH key passed: build-image.sh *-release). Turns the
# image into one that can be given to someone else, then checks it; any check that
# fails fails the build.
#   - no SSH key anywhere (phone's or root's): nobody logs in remotely
#   - no password: root locked (as in every image), phone locked until the first start
#   - first start: the lock screen asks for a new PIN (/var/lib/lpl/first-start), then
#     `phonectl setup` for the admin (root) password (/var/lib/lpl/first-start-admin)
#   - SSH keys only from a root-owned file (/etc/ssh/authorized_keys/%u), so a process
#     of phone can't add one: `phonectl ssh import|pair` with the admin password
#   - lock_on_start=yes, no wayvnc
#   - machine-id made on the first boot: image/first-boot-id.sh, run before this (all
#     images); checked here
set -eu

fail() { echo "release.sh: $*" >&2; exit 1; }

# -- changes --
usermod -p '!' phone                        # no PIN until the first start sets one
install -d -m 0755 /var/lib/lpl
for m in first-start first-start-admin; do
  : > "/var/lib/lpl/$m"; chmod 0644 "/var/lib/lpl/$m"
done
sed -i 's/^lock_on_start=.*/lock_on_start=yes/' /etc/lpl/device.conf
# keys only from root's file; sshd takes the first value it reads, and this drop-in
# sorts before lpl.conf (which also allows ~/.ssh/authorized_keys, for own builds)
printf '%s\n' '# Linux Pocket Lab release image (ADR 0022): keys only from this root-owned' \
  '# file; phonectl ssh import|pair add them, with the admin password.' \
  'AuthorizedKeysFile /etc/ssh/authorized_keys/%u' > /etc/ssh/sshd_config.d/00-lpl-release.conf
install -d -m 0755 /etc/ssh/authorized_keys

# -- checks: none of these may slip into a release image --
for f in /root/.ssh/authorized_keys /root/.ssh/authorized_keys2 \
         /home/*/.ssh/authorized_keys /home/*/.ssh/authorized_keys2; do
  [ ! -e "$f" ] || fail "SSH key in the image: $f"
done
[ -z "$(ls -A /etc/ssh/authorized_keys)" ] || fail "SSH key in the image: /etc/ssh/authorized_keys/"
grep -rhsE '^[[:space:]]*AuthorizedKeysCommand' /etc/ssh/sshd_config /etc/ssh/sshd_config.d \
  && fail "sshd: AuthorizedKeysCommand"
# what sshd will use (a throwaway host key: the image has none)
mkdir -p /run/sshd; k=$(mktemp -u); ssh-keygen -q -t ed25519 -N '' -f "$k"
sshd -T -h "$k" | grep -qx 'authorizedkeysfile /etc/ssh/authorized_keys/%u' \
  || { rm -f "$k" "$k.pub"; fail "sshd: AuthorizedKeysFile is not only /etc/ssh/authorized_keys/%u"; }
rm -f "$k" "$k.pub"
for u in root phone; do
  case "$(getent shadow "$u" | cut -d: -f2)" in
    '*'*|'!'*) ;;
    *) fail "$u has a password" ;;
  esac
done
grep -qx 'lock_on_start=yes' /etc/lpl/device.conf || fail "lock_on_start is not yes"
[ -f /var/lib/lpl/first-start ] && [ -f /var/lib/lpl/first-start-admin ] || fail "no first-start markers"
! dpkg-query -W -f '${Status}\n' wayvnc 2>/dev/null | grep -q 'install ok installed' \
  || fail "wayvnc installed (dev images only, ADR 0015)"
# netconsole (OnePlus 6 dev images: kernel log to the laptop) never in a release image
for f in /usr/share/lpl/netconsole.sh /etc/systemd/system/lpl-netconsole.service \
         /etc/udev/rules.d/90-lpl-netconsole.rules; do
  [ ! -e "$f" ] || fail "netconsole in the image: $f (dev images only)"
done
! grep -qs '^netconsole=' /etc/lpl/device.conf || fail "netconsole= in /etc/lpl/device.conf (dev images only)"
[ ! -s /etc/machine-id ] || fail "machine-id set"
[ ! -e /var/lib/dbus/machine-id ] || fail "dbus machine-id set"
[ "$(readlink /etc/systemd/system/systemd-firstboot.service)" = /dev/null ] \
  || fail "systemd-firstboot not masked"
ls /etc/ssh/ssh_host_*_key >/dev/null 2>&1 && fail "SSH host keys in the image (ADR 0019)"
# sudo: only the allowlist runs without a password (ADR 0020, 0021, 0022)
visudo -cq || fail "sudoers invalid"
grep -rhsE '^[^#]*NOPASSWD' /etc/sudoers /etc/sudoers.d | grep -qE 'NOPASSWD: *ALL' \
  && fail "passwordless sudo for everything"
for f in /etc/sudoers.d/*; do
  case "${f##*/}" in README|50-lpl) ;; *) fail "unexpected sudoers file: $f" ;; esac
done
[ -f /etc/systemd/system-preset/00-lpl.preset ] || fail "no preset guard (first-boot-id.sh)"
echo "release.sh: release image ok (no key, no password, first start, machine-id on first boot)"
