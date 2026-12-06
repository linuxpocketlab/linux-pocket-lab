#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run a build command; if it fails and its output shows a network error (mirror, DNS,
# TLS, timeouts), run it once more. Any other failure fails at once. Used by CI for the
# image builds (debootstrap downloads with wget and has no retry of its own; apt steps
# retry 3 times themselves, rootfs.yaml).
#   scripts/retry-on-network-error.sh make image
set -o pipefail
[ $# -gt 0 ] || { echo "usage: $0 COMMAND [ARGS...]" >&2; exit 2; }

# Messages from wget (debootstrap), apt, curl and the resolver.
NETWORK_ERRORS='Unable to establish SSL connection|Could not resolve|Temporary failure resolving|Temporary failure in name resolution|Failed to fetch|Unable to connect to|Connection timed out|Connection reset by peer|Connection refused|Network is unreachable|No route to host|Read error \(|GnuTLS: |TLS handshake|Hash Sum mismatch|50[234] (Bad Gateway|Service Unavailable|Gateway Time-?out)|Couldn.t download|Failed getting release file'

LOG=$(mktemp)
trap 'rm -f "$LOG"' EXIT
for attempt in 1 2; do
  "$@" 2>&1 | tee "$LOG"
  status=${PIPESTATUS[0]}
  [ "$status" -eq 0 ] && exit 0
  if [ "$attempt" -eq 1 ] && grep -Eq "$NETWORK_ERRORS" "$LOG"; then
    echo "::warning::build failed on a network error, retrying once:"
    grep -Em5 "$NETWORK_ERRORS" "$LOG" | sed 's/^/  /'
    sleep "${RETRY_DELAY:-30}"
    continue
  fi
  exit "$status"
done
