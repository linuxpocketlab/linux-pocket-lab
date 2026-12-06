#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Workaround (kernel 6.18.61 on the OnePlus 6, 2026-11-30): now and then the audio DSP's
# QRTR link is dead after a boot - the DSP runs and its channel is there, but it offers no
# QRTR services, so the SLIMbus and APR audio drivers wait for ever: no sound card.
# Closing and reopening the channel brings the services and the card. Why the link
# doesn't come up isn't known (docs/notes/mobian-kernel-6.18.61-no-sound-card.md).
# Does nothing when the link comes up by itself. Log: journalctl -u lpl-adsp-link
set -u
DRIVER=${LPL_QRTR_DRIVER:-/sys/bus/rpmsg/drivers/qcom_smd_qrtr}
WAIT=${LPL_ADSP_WAIT:-20}       # seconds for the link to come up by itself
SERVICE=769                     # QMI "SLIMbus control": only the audio DSP offers it

command -v qrtr-lookup >/dev/null || { echo "qrtr-lookup is missing (qrtr-tools)"; exit 1; }

# link_up SECONDS: the DSP's service shows up within that time
link_up() {
  i=0
  while :; do
    qrtr-lookup 2>/dev/null | awk -v s=$SERVICE '$1 == s {f = 1} END {exit !f}' && return 0
    [ $i -lt "$1" ] || return 1
    i=$((i + 1)); sleep 1
  done
}

link_up "$WAIT" && exit 0
for try in 1 2 3; do
  set -- "$DRIVER"/remoteproc-adsp:*.IPCRTR.*
  # e.g. the first boot, before the DSP firmware is there
  [ -e "$1" ] || { echo "no QRTR channel to the audio DSP: nothing to reconnect"; exit 0; }
  channel=${1##*/}
  echo "audio DSP offers no services: reconnecting $channel (try $try)"
  echo "$channel" > "$DRIVER/unbind" || echo "unbind failed"
  sleep 2
  # the DSP reopens the channel and it is usually bound again by itself
  [ -e "$DRIVER/$channel" ] || { echo "$channel" > "$DRIVER/bind"; } 2>/dev/null
  if link_up 10; then
    echo "audio DSP back after try $try"
    exit 0
  fi
done
echo "audio DSP still offers no services: no sound until a reboot"
exit 1
