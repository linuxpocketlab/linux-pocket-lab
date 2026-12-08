#!/bin/sh
# Stand-in for wpctl and pw-dump (tests/smoke.sh, linked under both names): the default
# output is an earpiece on a UCM "Voice Call" route, at 40 %; the card (id 48) offers the
# profiles in $PROFILES (JSON objects, comma-separated). As on the OnePlus 6 when PipeWire
# dropped HiFi (ADR 0026 note, 2026-12-08).
case "${0##*/} $1" in
"wpctl inspect")
    printf '%s\n' 'id 60, type PipeWire:Interface:Node' '    device.id = "48"' \
        '    device.profile.name = "Voice Call: Earpiece: sink"' \
        '  * node.description = "Built-in Audio Earpiece"' \
        '  * node.name = "alsa_output.platform-sound.Voice_Call__Earpiece__sink"' ;;
"wpctl get-volume")
    echo "Volume: 0.40" ;;
"pw-dump 48")
    printf '[{"id": 48, "type": "PipeWire:Interface:Device", "info": {"params": {"EnumProfile": [%s]}}}]\n' \
        "$PROFILES" ;;
*)
    exit 1 ;;
esac
