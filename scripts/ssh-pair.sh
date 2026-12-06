#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# make pair [KEY=~/.ssh/id_ed25519.pub]: send this laptop's public SSH key to a phone in
# pairing mode (`phonectl ssh pair` on the phone, ADR 0022), over the USB cable. Prints
# the key's fingerprint: the phone shows the same one before you confirm there.
set -euo pipefail
ADDR=10.66.0.1 PORT=2223
KEY=${1:-}
if [ -z "$KEY" ]; then
  for k in ~/.ssh/id_ed25519.pub ~/.ssh/id_ecdsa.pub ~/.ssh/id_rsa.pub; do
    [ -r "$k" ] && KEY=$k && break
  done
fi
[ -n "$KEY" ] && [ -r "$KEY" ] || { echo "ssh-pair: no public key (KEY=path/to/key.pub)" >&2; exit 2; }
case "$(head -c 200 "$KEY")" in
  *"PRIVATE KEY"*) echo "ssh-pair: $KEY is a private key: never send that" >&2; exit 2 ;;
esac
echo "Sending $KEY to $ADDR:$PORT (USB). Its fingerprint:"
ssh-keygen -lf "$KEY"
echo "Compare it with the phone's screen, then confirm there."
exec 3<>"/dev/tcp/$ADDR/$PORT" \
  || { echo "ssh-pair: no answer: is the phone in pairing mode (phonectl ssh pair) and on USB?" >&2; exit 1; }
head -n 1 "$KEY" >&3
read -r -t 600 answer <&3 || answer="no answer"
exec 3<&-
echo "Phone: $answer"
[ "$answer" = added ] && echo "Log in with: ssh phone@$ADDR"
[ "$answer" = added ]
