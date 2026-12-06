#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Mobile data, SMS and SIM check (ADR 0023), run INSIDE the VM as root (smoke.sh copies it,
# tests/fake-modem.py and tests/pty-answers.py to /tmp). The VM has no modem, so, in turn:
#   1. as booted: ModemManager runs, no modem; nothing is degraded
#   2. the REAL ModemManager in its test mode with a virtual modem on a fake AT port:
#      who may do what (polkit, D-Bus), the boot-time enable, SMS (storage on the SIM,
#      +CMTI: the session's watcher saving to the phone user's store and deleting the
#      modem's copy, notifications, the hook, list / read / delete), a connect the fake
#      modem can't finish
#   3. a MOCK ModemManager with a dummy link as the bearer: the root helper, its
#      arguments, the firewall condition, address / route / DNS, Wi-Fi, drops, roaming,
#      the SIM PIN
# Prints PASS/FAIL lines; exit 1 if any check failed. Puts everything back.
MM=org.freedesktop.ModemManager1
MMROOT=/org/freedesktop/ModemManager1
H=/usr/share/lpl/modem.py
L=qmapmux0.0
LOG=/run/lpl-fake-mm.log
RULES=/etc/polkit-1/rules.d/00-lpl.rules
FAILED=0
pass() { echo "PASS  modem: $1"; }
fail() { echo "FAIL  modem: $1"; FAILED=1; }
phone() { runuser -u phone -- env HOME=/home/phone "$@"; }
other() { runuser -u lplother -- "$@"; }
# until_ SECONDS COMMAND...: try until it succeeds
until_() { local n=$(($1 * 4)); shift; for _ in $(seq $n); do "$@" >/dev/null 2>&1 && return 0; sleep 0.25; done; return 1; }
# json EXPR: JSON on stdin as d, succeeds if EXPR is true
json() { python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(not ($1))"; }
data() { phone phonectl data status --json | json "$1"; }
modem() { phone phonectl modem status --json | json "$1"; }
ctl() { busctl call -- $MM $MMROOT lpl.test.Control "$@" >/dev/null; }
set_() { ctl Set ss "$1" "$2"; }
connects() { grep -c '^Connect ' $LOG; }

# the phone user's session, as the session's own programs see it
session() { phone env XDG_RUNTIME_DIR=/run/user/$(id -u phone) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u phone)/bus "$@"; }
NOTICES=/home/phone/.local/state/lpl/modem-notices.json
STORE=/home/phone/.local/share/lpl/sms
HOOK=/home/phone/.config/lpl/hooks/on-sms.d/90-test
HOOKLOG=/tmp/lpl-onsms.log
CALLS=/tmp/lpl-notify.log
watcher() { pgrep -u phone -f '^python3 .*phonectl sms watch$'; }
watcher_restart() {
  pkill -u phone -f '^python3 .*phonectl sms watch$'; until_ 5 sh -c '! pgrep -u phone -f "^python3 .*phonectl sms watch$"'
  session sh -c 'setsid phonectl sms watch >>~/.cache/lpl-sms-test.log 2>&1 &'
  until_ 5 watcher
}

cleanup() {
  systemctl stop -q lpl-mobile-data lpl-fake-mm lpl-fake-at lpl-sig-phone lpl-sig-other lpl-notify-mon 2>/dev/null
  umount $H 2>/dev/null
  rm -f $HOOK $HOOKLOG $CALLS $NOTICES /run/lpl-fake-at.log /tmp/lpl-sig*.log /tmp/lpl-pin /tmp/lpl-sig.py
  rm -rf $STORE
  session phonectl notify dismiss --all 2>/dev/null
  [ -e /root/lpl-rules.test ] && mv /root/lpl-rules.test $RULES && systemctl reload polkit
  rm -rf /run/systemd/system/ModemManager.service.d
  for l in $L lplwifi0 wlan9; do ip link del $l 2>/dev/null; done
  userdel lplother 2>/dev/null
  rm -rf /run/systemd/network/20-wired.network.d; networkctl reload
  rm -f /var/lib/lpl/modem.conf /run/lpl-mobile-data.json $LOG /tmp/lpl-data.out
  systemctl daemon-reload
  watcher >/dev/null || session sh -c 'setsid phonectl sms watch >/dev/null 2>&1 &'
  systemctl restart -q nftables
  systemctl restart -q ModemManager
  systemctl reset-failed -q lpl-mobile-data 2>/dev/null
  sync
}
trap cleanup EXIT
rm -f /var/lib/lpl/modem.conf /run/lpl-mobile-data.json $LOG /run/lpl-fake-at.log

# ---------- 1. as booted ----------
[ "$(watcher | wc -l)" = 1 ] && pass "the session runs one SMS watcher (phonectl sms watch)" \
  || fail "sms watcher in the session ($(watcher | wc -l) running; ~/.cache/sway.log)"
H755=/usr/lib/polkit-1/polkit-agent-helper-1
[ "$(stat -c '%a %U:%G' $H755)" = "755 root:root" ] && dpkg-statoverride --list $H755 | grep -qx "root root 755 $H755" \
  && [ -z "$(find /usr /bin /sbin -xdev -perm /6000 -path '*polkit*')" ] \
  && pass "polkit-agent-helper-1 not setuid (dpkg-statoverride)" || fail "polkit-agent-helper-1: setuid or no statoverride"
inst() { dpkg-query -W -f '${db:Status-Abbrev}' "$1" 2>/dev/null | grep -q '^ii'; }
inst modemmanager && inst polkitd && ! inst usb-modeswitch && ! inst libmbim-utils && ! inst pkexec \
  && pass "modemmanager + polkitd installed, no Recommends, no pkexec" || fail "packages"
until_ 20 systemctl is-active -q ModemManager && systemctl is-enabled -q ModemManager lpl-modem-enable \
  && [ "$(systemctl is-enabled lpl-mobile-data)" = static ] && [ "$(systemctl is-active lpl-mobile-data)" = inactive ] \
  && ! systemctl is-failed -q lpl-modem-enable \
  && pass "ModemManager and the boot-time enable on; mobile data off, never enabled" || fail "units after boot"
modem 'd == {"available": False, "reason": "no modem"}' \
  && data 'd["on"] is False and d["apn"] is None and d["roaming_allowed"] is False and d["firewall"] is True' \
  && phone phonectl data apn internet.test >/dev/null && ! phone phonectl data on 2>/tmp/lpl-data.out \
  && grep -q 'no modem' /tmp/lpl-data.out && pass "no modem: status says so, data on refused" \
  || { fail "without a modem"; cat /tmp/lpl-data.out; phone phonectl modem status --json; }
rm -f /var/lib/lpl/modem.conf
R=$(resolvectl status | sed -n '/^Global/,/^Link/p')
grep -q -- '-LLMNR -mDNS' <<<"$R" && [ -z "$(ss -Hlntu '( sport = :5355 or sport = :5353 )' | grep -v firefox)" ] \
  && pass "systemd-resolved: no LLMNR, no multicast DNS, nothing listening" || fail "LLMNR / mDNS (resolved.conf.d/lpl.conf)"

# ---------- 2. the real ModemManager, test mode, virtual modem ----------
# no watcher yet: it would save the virtual modem's stored message and delete it there
pkill -u phone -f '^python3 .*phonectl sms watch$'; rm -rf $NOTICES $STORE
T0=$(date +%s)
useradd -r -s /usr/sbin/nologin lplother
systemd-run --quiet --collect --unit=lpl-fake-at python3 /tmp/fake-modem.py at
mkdir -p /run/systemd/system/ModemManager.service.d
printf '[Service]\nExecStart=\nExecStart=/usr/sbin/ModemManager --test-enable --test-no-udev --test-no-qrtr --no-auto-scan\n' \
  > /run/systemd/system/ModemManager.service.d/lpl-test.conf
systemctl daemon-reload && systemctl restart ModemManager \
  && until_ 15 busctl call $MM $MMROOT $MM.Test SetProfile ssas t1 generic 1 abstract:lplport0 \
  || fail "ModemManager test mode"
until_ 60 modem 'd["available"] and d["state"] in ("enabled", "searching", "registered")' \
  && until_ 10 sh -c 'journalctl -b -q -t lpl-modem | grep -q "modem enabled"' \
  && pass "restarted ModemManager: lpl-modem-enable enables the (virtual) modem" \
  || { fail "modem enable at start"; journalctl -b -q --no-pager -u ModemManager -u lpl-modem-enable | tail -n 40; journalctl -b -q -u lpl-fake-at | grep unknown | sort -u -k6; }

# (polkit is reloaded, never restarted: ModemManager.service Requires= it, so a restart
# of polkit would restart ModemManager and lose the virtual modem)
# polkit: asked about a process of the active local session (the compositor), which
# Debian's defaults would allow all of this
SWAY=$(pgrep -ox sway)
ACTIONS="$MM.Device.Control $MM.Messaging $MM.Location $MM.Contacts org.freedesktop.login1.reboot org.freedesktop.login1.power-off org.freedesktop.login1.suspend org.freedesktop.systemd1.manage-units"
allowed() { local a; for a in $ACTIONS; do phone pkcheck --action-id "$a" --process "$SWAY" >/dev/null 2>&1 && echo "$a"; done; }
GOT=$(allowed)
[ -n "$SWAY" ] && [ -z "$GOT" ] && pass "polkit refuses phone's active session every ModemManager and logind action" \
  || fail "polkit allows phone: $GOT"
ok=1; for a in $ACTIONS; do pkcheck --action-id "$a" --process $$ >/dev/null 2>&1 || ok=; done
[ -n "$ok" ] && pass "polkit allows root" || fail "polkit refuses root"
mv $RULES /root/lpl-rules.test && systemctl reload polkit && sleep 2
CONTROL=$(allowed)
mv /root/lpl-rules.test $RULES && systemctl reload polkit && sleep 2
grep -qx "$MM.Device.Control" <<<"$CONTROL" && grep -qx org.freedesktop.login1.reboot <<<"$CONTROL" && [ -z "$(allowed)" ] \
  && pass "control: without 00-lpl.rules the same session would be allowed (the rule is what refuses)" \
  || fail "polkit control check (allowed without the rule: $CONTROL)"
phone busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager CanReboot | grep -qx 's "no"' \
  && ! phone systemctl --no-ask-password restart ssh >/dev/null 2>&1 \
  && pass "logind and systemd refuse phone: CanReboot no, no unit restart" || fail "logind / systemd as phone"

# D-Bus and mmcli
state_is() { mmcli -J -m any | json "d['modem']['generic']['state'] in $1"; }
mmcli -m any --disable >/dev/null && until_ 10 state_is '("disabled",)' && mmcli -m any --enable >/dev/null \
  && until_ 10 state_is '("enabled", "searching", "registered")' \
  && pass "root may disable and enable the modem (mmcli)" || fail "root: mmcli disable / enable"
# the stored SMS (its object number is ModemManager's choice)
sms_path() { phone mmcli -m any --messaging-list-sms | grep -o "$MMROOT/SMS/[0-9]*" | head -n 1; }
until_ 15 sh -c 'runuser -u phone -- mmcli -m any --messaging-list-sms | grep -q /SMS/'
SMSP=$(sms_path); N=${SMSP##*/}
[ -n "$N" ] && until_ 10 sh -c "runuser -u phone -- mmcli -s $N | grep -q 'Code 111111'" \
  && pass "phone reads the modem's state and SMS" || { fail "phone reading SMS"; mmcli -m any --messaging-list-sms; }
denied() { local out; out=$(phone mmcli -m any "$@" 2>&1) && return 1; grep -qiE 'AccessDenied|rejected send' <<<"$out" || { echo "$out"; return 1; }; }
denied --disable && denied --simple-connect=apn=x && denied "--messaging-delete-sms=$N" \
  && state_is '("enabled", "searching", "registered")' && [ "$(sms_path)" = "$SMSP" ] \
  && pass "phone may not disable, connect or delete an SMS (D-Bus)" || fail "phone: mmcli changes"
[ -n "$N" ] && phone busctl get-property $MM "$SMSP" $MM.Sms Text | grep -q 111111 \
  && ! other busctl get-property $MM "$SMSP" $MM.Sms Text >/dev/null 2>&1 \
  && ! other busctl call $MM $MMROOT org.freedesktop.DBus.ObjectManager GetManagedObjects >/dev/null 2>&1 \
  && ! other busctl call $MM "$SMSP" org.freedesktop.DBus.Properties GetAll s $MM.Sms >/dev/null 2>&1 \
  && ! other mmcli -s "$N" 2>/dev/null | grep -q 111111 \
  && pass "another user reads nothing (D-Bus)" || fail "another user can read the modem"

# SMS (ADR 0023): the watcher, with a hook and a monitor of what is sent to the
# notification daemon (every argument of every Notify call)
# every Notify call, with all its arguments (3: title, 4: body)
calls() { python3 -c '
import json
for line in open("'$CALLS'"):
    try: m = json.loads(line)
    except ValueError: continue
    if m.get("member") == "Notify" and m.get("type") == "method_call":
        print(json.dumps(m["payload"]["data"]))'; }
ncalls() { calls | wc -l; }
nhooks() { cat $HOOKLOG 2>/dev/null | wc -l; }
hooked() { [ "$(nhooks)" = "$1" ]; }
sms() { session phonectl sms "$@"; }
sms_id() { sms list --json | python3 -c 'import json,sys; print(next(m["id"] for m in json.load(sys.stdin) if m["text"] == sys.argv[1]))' "$1"; }
incoming() { python3 /tmp/fake-modem.py sms "$@" >/dev/null; }
# messages in the store; copies left on the modem
saved() { sms list --json | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))'; }
on_modem() { runuser -u phone -- mmcli -m any --messaging-list-sms | grep -c /SMS/; }

# The watcher's first run, from nothing: the virtual modem's stored message and one that
# arrives while nothing watches are old. The modem is disabled at first.
sleep 2; pkill -u phone -f '^python3 .*phonectl sms watch$'
incoming +15550111 'before the first run'
until_ 15 sh -c '[ "$(runuser -u phone -- mmcli -m any --messaging-list-sms | grep -c /SMS/)" = 2 ]'
mmcli -m any --disable >/dev/null && until_ 10 state_is '("disabled",)' || fail "disabling the modem"
rm -f $NOTICES $HOOKLOG $CALLS; session phonectl notify dismiss --all
session mkdir -p ${HOOK%/*}
printf '#!/bin/sh\necho "$@" >> %s\n' $HOOKLOG > $HOOK; chown phone: $HOOK; chmod 755 $HOOK
systemd-run --quiet --collect --unit=lpl-notify-mon -p User=phone -p StandardOutput=file:$CALLS \
  busctl --address=unix:path=/run/user/$(id -u phone)/bus --json=short monitor --match="interface='org.freedesktop.Notifications',member='Notify'"
sleep 1; watcher_restart; sleep 4
[ "$(ncalls) $(nhooks)" = "0 0" ] && [ ! -e $NOTICES ] \
  && pass "sms watch, first run, modem disabled: nothing recorded yet" \
  || { fail "sms watch: first run before the modem is enabled"; calls; cat $NOTICES; }
mmcli -m any --enable >/dev/null
until_ 20 test -e $NOTICES; sleep 3
[ "$(ncalls) $(nhooks)" = "1 0" ] && calls | json 'd[3:5] == ["2 stored SMS", ""]' \
  && json 'len(d["saved"]) == 2 and d["announce"] == {"stored": 0, "new": []} and d["first"] is False' < $NOTICES \
  && [ "$(stat -c '%U %a' $NOTICES)" = "phone 600" ] \
  && pass "sms watch, first run: one notification \"2 stored SMS\", no body, no on-sms hook" \
  || { fail "sms watch: first run"; calls; cat $HOOKLOG $NOTICES; tail -n 5 /home/phone/.cache/lpl-sms-test.log; }
until_ 10 sh -c '[ "$(runuser -u phone -- mmcli -m any --messaging-list-sms | grep -c /SMS/)" = 0 ]'
[ "$(saved)" = 2 ] && [ "$(on_modem)" = 0 ] && [ "$(grep -c '^AT+CMGD=' /run/lpl-fake-at.log)" = 2 ] \
  && sms list --json | json 'len(d) == 2 and "111111" in d[0]["text"] + d[1]["text"] and "before the first run" in (d[0]["text"], d[1]["text"]) and [m["id"] for m in d] == [1, 2]' \
  && pass "first run: both saved in the store (IDs 1, 2), then deleted on the modem (AT+CMGD)" \
  || { fail "first run: store / modem copies ($(saved) saved, $(on_modem) on the modem)"; sms list; grep CMGD /run/lpl-fake-at.log; }
[ "$(stat -c '%U %a' $STORE)" = "phone 700" ] && [ "$(stat -c '%U %a' $STORE/*.json | sort -u)" = "phone 600" ] \
  && ! ls $STORE/.new-* 2>/dev/null && ! other ls $STORE >/dev/null 2>&1 && ! other cat $STORE/1.json >/dev/null 2>&1 \
  && pass "the SMS store: folder 0700, a 0600 file per message, phone's; another user can't list or read it" \
  || { fail "SMS store permissions"; ls -la $STORE; }
watcher_restart && sleep 4 && [ "$(ncalls) $(nhooks)" = "1 0" ] && [ "$(saved)" = 2 ] \
  && pass "the watcher restarted after its first run: nothing saved or announced again" \
  || fail "stored SMS announced after the first run ($(ncalls) $(nhooks), $(saved) saved)"

# storage: the SIM, chosen by the boot-time enable
busctl get-property $MM "$(mmcli -L | grep -o "$MMROOT/Modem/[0-9]*")" $MM.Modem.Messaging DefaultStorage | grep -qx 'u 1' \
  && grep -qx 'AT+CPMS="SM","SM","SM"' /run/lpl-fake-at.log && journalctl -b -q -t lpl-modem | grep -q 'stored on the SIM' \
  && pass "SMS storage: the boot-time enable chooses the SIM (the modem's own was the default)" \
  || { fail "SMS storage on the SIM"; grep CPMS /run/lpl-fake-at.log; mmcli -m any --messaging-status; }

# who sees the signal: the same listener as phone (control) and as another user
cat > /tmp/lpl-sig.py <<'PY'
from gi.repository import Gio, GLib
bus = Gio.bus_get_sync(Gio.BusType.SYSTEM)
bus.signal_subscribe(None, None, None, None, None, 0,
                     lambda *a: print(a[1], a[2], a[4], a[5].unpack(), flush=True) if "ModemManager1" in a[2] else None)
print("listening", flush=True)
GLib.MainLoop().run()
PY
chmod 644 /tmp/lpl-sig.py
for u in phone lplother; do
  systemd-run --quiet --collect --unit=lpl-sig-${u#lpl} -p User=$u -p StandardOutput=file:/tmp/lpl-sig-${u#lpl}.log python3 /tmp/lpl-sig.py
done
until_ 10 grep -q listening /tmp/lpl-sig-phone.log; until_ 10 grep -q listening /tmp/lpl-sig-other.log
incoming +15550123 'Your code is 424242'
until_ 15 hooked 1 && sleep 1 && ID=$(sms_id 'Your code is 424242') && [ "$ID" = 3 ] && [ "$(cat $HOOKLOG)" = "$ID" ] \
  && [ "$(ncalls)" = 2 ] && calls | tail -n 1 | json 'd[3:5] == ["New SMS", ""]' \
  && until_ 10 sh -c '[ "$(runuser -u phone -- mmcli -m any --messaging-list-sms | grep -c /SMS/)" = 0 ]' \
  && pass "an SMS arrives (+CMTI): saved, deleted on the modem; \"New SMS\", no body; the on-sms hook gets the store's ID" \
  || { fail "sms watch: +CMTI"; calls; cat $HOOKLOG; sms list; }
grep -q ' Added ' /tmp/lpl-sig-phone.log && [ "$(grep -v '^listening' /tmp/lpl-sig-other.log | wc -l)" = 0 ] \
  && pass "the new-SMS signal: phone receives it, another user receives nothing" \
  || { fail "SMS signal (D-Bus policy)"; head /tmp/lpl-sig-phone.log /tmp/lpl-sig-other.log; }
systemctl stop -q lpl-sig-phone lpl-sig-other
SECRETS='424242|111111|[+]1555|155501|Your code|before the first|first half|second half|kept on the modem|evil |after the restart|after a delete'
# The journal's messages only (-o cat): its line prefix has PIDs, and a PID 155501 is no leak.
leaked() {
  calls | grep -qE "$SECRETS" || session makoctl list | grep -qE "$SECRETS" \
    || grep -qE "$SECRETS" /home/phone/.cache/sway.log /home/phone/.cache/lpl-sms-test.log $NOTICES \
    || journalctl -b -q --no-pager -o cat --since=@$T0 _UID=$(id -u phone) | grep -qE "$SECRETS" \
    || journalctl -b -q --no-pager -o cat --since=@$T0 -t lpl-modem -t sudo | grep -qE "$SECRETS"
}
! leaked && [ "$(session makoctl list | grep -c 'New SMS')" = 1 ] && session makoctl list | grep -q '2 stored SMS' \
  && pass "no number or text in the notifications, the logs, the journal or the watcher's record" || fail "SMS content leaked"

# a long message: told once, when it is complete
incoming +15550199 'first half, ' 7 2 1; sleep 3; a="$(ncalls) $(nhooks)"
incoming +15550199 'second half' 7 2 2
[ "$a" = "2 1" ] && until_ 15 hooked 2 && sleep 1 && [ "$(ncalls) $(nhooks)" = "3 2" ] \
  && [ "$(tail -n 1 $HOOKLOG)" = "$(sms_id 'first half, second half')" ] && [ "$(saved)" = 4 ] \
  && until_ 10 sh -c '[ "$(runuser -u phone -- mmcli -m any --messaging-list-sms | grep -c /SMS/)" = 0 ]' \
  && pass "a message in two parts: saved as one, once complete; one notification and one hook" || { fail "multipart SMS ($a, $(ncalls) $(nhooks))"; sms list; }

# no repeat: the modem enabled again, the watcher restarted, ModemManager restarted
# the store keeps them, IDs and all: the modem enabled again, the watcher restarted,
# ModemManager restarted
LIST=$(sms list --json)
mmcli -m any --disable >/dev/null && until_ 10 state_is '("disabled",)' && mmcli -m any --enable >/dev/null \
  && until_ 10 state_is '("enabled", "searching", "registered")' && sleep 4 && [ "$(sms list --json)" = "$LIST" ] \
  && [ "$(ncalls) $(nhooks)" = "3 2" ] && pass "the modem enabled again: the store unchanged, nothing announced twice" \
  || { fail "repeat after re-enable ($(ncalls) $(nhooks))"; sms list; }
watcher_restart && sleep 4 && [ "$(ncalls) $(nhooks)" = "3 2" ] && [ "$(sms list --json)" = "$LIST" ] \
  && pass "the watcher restarted (a new session): the store unchanged, nothing announced twice" || fail "repeat after a watcher restart ($(ncalls) $(nhooks))"
systemctl restart ModemManager && until_ 15 busctl call $MM $MMROOT $MM.Test SetProfile ssas t1 generic 1 abstract:lplport0 \
  && until_ 60 modem 'd["available"] and d["state"] in ("enabled", "searching", "registered")' && sleep 4 \
  && [ "$(sms list --json)" = "$LIST" ] && [ "$(on_modem)" = 0 ] && [ "$(ncalls) $(nhooks)" = "3 2" ] \
  && incoming +15550123 'after the restart' && until_ 15 hooked 3 && [ "$(ncalls)" = 4 ] \
  && [ "$(tail -n 1 $HOOKLOG)" = 5 ] && [ "$(sms_id 'after the restart')" = 5 ] \
  && pass "ModemManager restarted: all 4 still in the store, none on the modem; a new one is saved (ID 5) and announced" \
  || { fail "after a ModemManager restart ($(ncalls) $(nhooks))"; sms list; on_modem; }

# the helper can't delete (stand-in: it fails): saved and told once, the copy stays on
# the modem; the next look deletes it, and nothing is saved twice
mount --bind /bin/false $H
incoming +15550177 'kept on the modem'
until_ 15 hooked 4 && sleep 2 && [ "$(on_modem)" = 1 ] && watcher_restart && sleep 4 && [ "$(on_modem)" = 1 ] \
  && umount $H && watcher_restart && until_ 10 sh -c '[ "$(runuser -u phone -- mmcli -m any --messaging-list-sms | grep -c /SMS/)" = 0 ]' \
  && sleep 2 && [ "$(ncalls) $(nhooks)" = "5 4" ] && [ "$(saved)" = 6 ] \
  && [ "$(sms list --json | grep -c 'kept on the modem')" = 1 ] && grep -q "modem's copy .* stays" /home/phone/.cache/lpl-sms-test.log \
  && pass "the modem's copy not deleted (helper failing): saved and told once, deleted at a later look" \
  || { fail "helper failing: $(ncalls) $(nhooks), $(saved) saved, $(on_modem) on the modem"; umount $H 2>/dev/null; sms list; }

# list / read as phone, delete through the helper; hostile text stays text
incoming +15550123 $'evil \e]0;title\a\e[2J \xe2\x80\xae end'
until_ 15 hooked 5
ID=$(sms_id 'Your code is 424242')
sms list --json | json 'all(set(m) == {"id", "time", "number", "text"} for m in d)' \
  && json 'set(d) == {"time", "number", "text"} and d["text"] == "Your code is 424242" and d["number"] == "+15550123" and d["time"]' < $STORE/$ID.json \
  && sms list | grep -q 'Your code is 424242' && sms read $ID | grep -qx 'from:    +15550123' \
  && sms read $ID --json | json 'd["text"] == "Your code is 424242" and d["id"] == '$ID \
  && ! sms read 999999 2>/dev/null && ! sms read x 2>/dev/null \
  && pass "phonectl sms list | read [--json] as phone, from the store (one JSON file: time, number, text)" || { fail "sms list / read"; sms list; }
EVIL=$(sms list --json | python3 -c 'import json,sys; print(next(m["id"] for m in json.load(sys.stdin) if (m["text"] or "").startswith("evil")))')
OUT=$(sms list; sms read $EVIL)
grep -q 'evil ]0;title\[2J' <<<"$OUT" && ! grep -qP '[\x00-\x08\x0b-\x1f\x7f]|\xe2\x80\xae' <<<"$OUT" \
  && pass "an SMS with terminal escapes: shown without control characters" || { fail "SMS control characters"; cat -v <<<"$OUT"; }
! other phonectl sms list 2>/dev/null | grep -q 424242 && ! other sudo -n $H sms delete 1 >/dev/null 2>&1 \
  && ! other find $STORE >/dev/null 2>&1 \
  && pass "another user: none of phone's SMS listed, no delete through the helper" || fail "SMS as another user"
: > /run/lpl-fake-at.log
sms delete $ID | grep -qx "SMS $ID deleted" && [ ! -e $STORE/$ID.json ] && ! sms read $ID 2>/dev/null \
  && ! grep -q '^AT+CMGD=' /run/lpl-fake-at.log \
  && ! sms delete $ID 2>/tmp/lpl-data.out && grep -q "no SMS $ID" /tmp/lpl-data.out && ! sms delete x 2>/dev/null \
  && sms read $EVIL >/dev/null && [ "$(saved)" = 6 ] \
  && pass "phonectl sms delete: from the store, as phone, no root (the modem untouched)" || { fail "sms delete"; cat /tmp/lpl-data.out; sms list; }
sms delete $EVIL >/dev/null; incoming +15550123 'after a delete'
until_ 15 hooked 6 && [ "$EVIL" = 7 ] && [ "$(sms_id 'after a delete')" = 8 ] && [ "$(tail -n 1 $HOOKLOG)" = 8 ] \
  && pass "IDs are never reused (the highest, 7, deleted: the next is 8)" || { fail "store IDs after a delete"; sms list; }
! leaked && pass "still no SMS content in the notifications, logs or journal" || fail "SMS content leaked (later checks)"
systemctl stop -q lpl-notify-mon

# data on against the real ModemManager: allowed through, the fake modem can't connect
phone phonectl data apn internet.test >/dev/null
! phone phonectl data on >/tmp/lpl-data.out 2>&1 && grep -q 'mobile data is off: ' /tmp/lpl-data.out \
  && ! grep -qiE 'polkit|authori|AccessDenied' /tmp/lpl-data.out \
  && data 'd["on"] is False and d["connecting"] is False and d["ended"]' \
  && ! systemctl is-failed -q lpl-mobile-data && [ -z "$(ip -o link show type dummy 2>/dev/null | grep $L)" ] \
  && pass "data on, real ModemManager: connect asked as root, the fake modem's error reported, off" \
  || fail "data on with the virtual modem"
echo "      ($(tail -n 1 /tmp/lpl-data.out))"

systemctl stop lpl-fake-at lpl-modem-enable ModemManager
rm -rf /run/systemd/system/ModemManager.service.d; systemctl daemon-reload
rm -f /var/lib/lpl/modem.conf

# ---------- 3. mock ModemManager ----------
systemd-run --quiet --collect --unit=lpl-fake-mm python3 /tmp/fake-modem.py mm
until_ 15 grep -qx owner $LOG || { fail "mock ModemManager"; journalctl -b -q --no-pager -u lpl-fake-mm; exit 1; }
set_ state 8
modem 'd["state"] == "registered" and d["registration"] == "home" and d["roaming"] is False and d["operator"] == "Test Net" and d["technology"] == "lte" and d["signal"] == 71' \
  && modem 'not any(k in d for k in ("imei", "imsi", "number", "numbers"))' \
  && phone phonectl modem status | grep -q 'home, Test Net, lte' \
  && pass "phonectl modem status [--json]: state, network; no identifying numbers" || { fail "modem status"; phone phonectl modem status --json; }

# the helper's arguments: sudo lets only these forms through, the helper checks again
BAD=
nopass() { local out; out=$(phone sudo -n $H "$@" 2>&1) && return 1; grep -q 'password is required' <<<"$out"; }
for a in "" "data" "data status" "data on x" "roaming" "roaming maybe" "boot" "run" "cleanup" "apn" \
         "apn -x" "apn .x" "apn a,b" "apn a=b" "apn a;id" "apn a/b" "--help" \
         "sms" "sms delete" "sms delete x" "sms delete -1" "sms delete 1 2" "sms list" "sms read 1" \
         "sim" "sim unlock 1234" "sim lock" "sim unlock --"; do
  nopass $a || BAD+=" [$a]"
done
nopass apn "a b" || BAD+=" [apn 'a b']"
nopass apn $'a\nb' || BAD+=" [apn newline]"
nopass sms delete "1 x" || BAD+=" [sms delete '1 x']"
[ -z "$BAD" ] && pass "sudo refuses every other form of the helper's arguments" || fail "sudo lets through:$BAD"
LONG=$(printf 'a%.0s' $(seq 101))
rc() { "$@" >/dev/null 2>&1; echo $?; }
[ "$(rc phone sudo -n $H "data on")" = 2 ] && [ "$(rc phone sudo -n $H apn "$LONG")" = 2 ] \
  && [ "$(rc $H apn 'a b')" = 2 ] && [ "$(rc $H apn -x)" = 2 ] && [ "$(rc $H data on x)" = 2 ] \
  && [ "$(rc $H sim unlock 1234)" = 2 ] && [ "$(rc $H sms delete x)" = 2 ] \
  && [ "$(rc $H sms delete 12345678901)" = 2 ] \
  && [ "$(rc phone $H apn x)" = 2 ] && ! phone phonectl data apn 'a b' 2>/dev/null && ! phone phonectl data apn "$LONG" 2>/dev/null \
  && [ ! -e /var/lib/lpl/modem.conf ] && [ "$(connects)" = 0 ] \
  && pass "the helper refuses bad arguments itself; nothing written" || fail "helper argument checks"
! phone phonectl data on 2>/tmp/lpl-data.out && grep -q 'no APN set' /tmp/lpl-data.out && [ "$(connects)" = 0 ] \
  && pass "data on refused without an APN" || fail "data on without APN"
phone phonectl data apn internet.test >/dev/null && [ "$(stat -c '%U %a' /var/lib/lpl/modem.conf)" = "root 644" ] \
  && grep -qx apn=internet.test /var/lib/lpl/modem.conf && grep -qx roaming=no /var/lib/lpl/modem.conf \
  && ! phone sh -c 'echo roaming=yes >> /var/lib/lpl/modem.conf' 2>/dev/null && ! phone rm -f /var/lib/lpl/modem.conf 2>/dev/null \
  && data 'd["apn"] == "internet.test" and d["roaming_allowed"] is False' \
  && pass "phonectl data apn: stored root-owned, roaming off by default" || fail "data apn"

# the firewall: asked from the kernel
refused() { ! phone phonectl data on 2>/tmp/lpl-data.out && grep -q "firewall isn't loaded" /tmp/lpl-data.out; }
nft delete table inet lpl
data 'd["firewall"] is True'; STALE=$?          # the record doesn't know
refused; a=$?
echo 'table inet lpl { chain input { type filter hook input priority filter; policy accept; }; }' | nft -f -
refused; b=$?
systemctl stop nftables; refused; c=$?
systemctl restart nftables
[ "$STALE $a $b $c" = "0 0 0 0" ] && [ "$(connects)" = 0 ] && ! ip link show $L >/dev/null 2>&1 \
  && pass "data on refused without table inet lpl dropping input (deleted by hand, accepting, service stopped)" \
  || { fail "data on without the firewall (record stale, deleted, accept, stopped: $STALE $a $b $c)"; cat /tmp/lpl-data.out; }

# The VM's own wired link (networkd, metric 1024) beats mobile data: first as it is, then
# without its default routes, so that mobile data is the only link to the world.
WIRED=$(ip -j -4 route show default | python3 -c 'import json,sys; print(next(r["dev"] for r in json.load(sys.stdin) if r["dev"].startswith("en")))')
phone phonectl data on >/dev/null && ip -j -4 route show default | json 'sorted(r["metric"] for r in d) == [1024, 2048]' \
  && ip route get 192.0.2.1 | grep -q "dev $WIRED " && data 'd["dns_default"] is False' \
  && pass "a wired link up: its route (metric 1024) and DNS win over mobile data (2048)" \
  || { fail "wired before mobile data"; ip route; phone phonectl data status --json; }
phone phonectl data off >/dev/null; : > $LOG; echo owner >> $LOG
# a runtime drop-in: no gateway from DHCP or router advertisements (SSH is on-link)
mkdir -p /run/systemd/network/20-wired.network.d
printf '[DHCPv4]\nUseGateway=no\nUseRoutes=no\n[IPv6AcceptRA]\nUseGateway=no\n' > /run/systemd/network/20-wired.network.d/lpl-test.conf
networkctl reload
nodefault() { [ -z "$(ip -4 route show default dev $WIRED; ip -6 route show default dev $WIRED)" ]; }
until_ 20 nodefault || { fail "taking the wired default routes away"; ip route; ip -6 route; }

# connected: address, route, MTU, DNS
dnsdef() { resolvectl default-route $L | grep -q ": $1\$"; }
configured() {
  ip -j addr show dev $L | json 'd[0]["mtu"] == 1430 and "UP" in d[0]["flags"] and {"10.99.0.2/30", "fd99::2/64"} <= {a["local"] + "/" + str(a["prefixlen"]) for a in d[0]["addr_info"]}' \
    && ip -j -4 route show default dev $L | json 'len(d) == 1 and d[0]["gateway"] == "10.99.0.1" and d[0]["metric"] == 2048' \
    && ip -j -6 route show default dev $L | json 'len(d) == 1 and d[0]["gateway"] == "fd99::1" and d[0]["metric"] == 2048' \
    && for s in 10.99.0.53 10.99.0.54 fd99::53; do resolvectl dns $L | grep -qw "$s" || return 1; done
}
clean() {
  [ -z "$(ip -o addr show dev $L)" ] && [ -z "$(ip -4 route show dev $L; ip -6 route show default dev $L)" ] \
    && ip -j link show dev $L | json '"UP" not in d[0]["flags"]' && [ -z "$(resolvectl dns $L | cut -d: -f2- | tr -d ' ')" ]
}
off() { data 'd["on"] is False and d["connecting"] is False' && [ "$(systemctl is-active lpl-mobile-data)" = inactive ]; }
phone phonectl data on >/tmp/lpl-data.out 2>&1 && grep -q "mobile data on ($L: 10.99.0.2/30" /tmp/lpl-data.out \
  && configured && grep -qx 'Connect allow-roaming=False apn=internet.test ip-type=4' $LOG \
  && pass "data on: APN, IPv4+IPv6, roaming not allowed; address, MTU 1430, routes metric 2048, DNS" \
  || { fail "data on"; cat /tmp/lpl-data.out $LOG; ip addr show $L; ip route; resolvectl status $L; journalctl -b -q --no-pager -u lpl-mobile-data | tail -n 20; }
# the network's MTU above the link's (rmnet: 1496, the network: 1500): the link keeps its own
phone phonectl data off >/dev/null; ip link del $L 2>/dev/null; set_ mtu 1500   # the real one removes it
phone phonectl data on >/tmp/lpl-data.out 2>&1 && ip -j link show dev $L | json 'd[0]["mtu"] == 1496 and "UP" in d[0]["flags"]' \
  && pass "data on: an MTU above the link's (1500 > 1496) keeps the link's" \
  || { fail "MTU above the link's"; cat /tmp/lpl-data.out; ip link show $L; journalctl -b -q --no-pager -u lpl-mobile-data | tail -n 5; }
phone phonectl data off >/dev/null; set_ mtu 1430
phone phonectl data on >/dev/null 2>&1; until_ 10 configured || fail "data on again (MTU 1430)"
until_ 5 dnsdef yes && data 'd["on"] and d["interface"] == "qmapmux0.0" and d["dns_default"] is True and d["ended"] is None and "10.99.0.2/30" in d["addresses"]' \
  && phone phonectl data status | grep -q 'DNS: *over mobile data' \
  && pass "data status; the only good link: DNS default route" || { fail "data status"; phone phonectl data status --json; }
ip link add lplwifi0 type dummy && ip link set lplwifi0 up && ip addr add 10.98.0.2/24 dev lplwifi0 \
  && ip route add default via 10.98.0.1 dev lplwifi0 metric 300
until_ 5 dnsdef no && until_ 5 data 'd["dns_default"] is False' && ip route get 192.0.2.1 | grep -q 'dev lplwifi0' \
  && pass "a better default route (Wi-Fi, metric 300) appears: traffic and DNS go there" || fail "DNS with Wi-Fi"
systemctl restart systemd-resolved; sleep 2
configured && dnsdef no && pass "the link's DNS settings survive a restart of systemd-resolved" || fail "resolved restart"
ip link del lplwifi0
until_ 5 dnsdef yes && pass "Wi-Fi gone: mobile data is the DNS default route again" || fail "DNS after Wi-Fi left"
N=$(connects); phone phonectl data on | grep -q 'on already' && [ "$(connects)" = "$N" ] \
  && pass "data on again: nothing to do" || fail "data on twice"
phone phonectl data off | grep -qx 'mobile data off' && off && clean && grep -qx Disconnect $LOG && data 'd["ended"] is None' \
  && pass "data off: disconnected, no address, route or DNS left, link down" \
  || { fail "data off"; ip addr show $L; resolvectl status $L; }

# Wi-Fi there first
ip link add lplwifi0 type dummy && ip link set lplwifi0 up && ip addr add 10.98.0.2/24 dev lplwifi0 \
  && ip route add default via 10.98.0.1 dev lplwifi0 metric 300
phone phonectl data on >/dev/null && dnsdef no && data 'd["dns_default"] is False' \
  && pass "data on with Wi-Fi up: never the DNS default route" || fail "data on with Wi-Fi"
ip link del lplwifi0

# The connection drops: the service stays, takes the link's settings off and connects
# again (the first try after 5 s, refused by the network here; the next 15 s later works).
N=$(connects); set_ fail "no service"; ctl Drop
until_ 4 data 'd["reconnecting"] == "the connection dropped" and d["connecting"] and not d["on"] and d["why"] is None' && clean \
  && phone phonectl data status | grep -q '^mobile data: reconnecting (the connection dropped; 0 tries so far)' \
  && until_ 10 sh -c "[ \$(grep -c '^Connect ' $LOG) -gt $N ]" && until_ 2 data 'd["reconnect_tries"] == 1' \
  && phone phonectl data on | grep -q 'reconnecting after a drop' \
  && set_ fail "" && until_ 20 data 'd["on"] and d["reconnects"] == 1 and d["reconnecting"] is None' && configured \
  && pass "the connection drops: link cleaned, reconnecting (data status says so), back after a failed try" \
  || { fail "connection drop and reconnect"; phone phonectl data status --json; journalctl -b -q --no-pager -u lpl-mobile-data -o cat | tail -n 10; }
ctl Drop; until_ 4 data 'd["reconnecting"]' && phone phonectl data off >/dev/null && off && clean && data 'd["why"] == "switched off"' \
  && pass "data off while waiting to reconnect: off" || { fail "data off while reconnecting"; phone phonectl data status --json; }
phone phonectl data on >/dev/null && ctl Drop && until_ 4 data 'd["reconnecting"]' && N=$(connects) && nft delete table inet lpl
until_ 8 off && clean && data '"firewall" in d["ended"]' && [ "$(connects)" = "$N" ] \
  && pass "the firewall table goes while reconnecting: data ends, no connect" || { fail "firewall removed while reconnecting"; phone phonectl data status --json; }
systemctl restart nftables
phone phonectl data on >/dev/null && nft delete table inet lpl
until_ 8 off && clean && data '"firewall" in d["ended"]' \
  && pass "the firewall table goes while data is on: data ends" || { fail "firewall removed while on"; phone phonectl data status --json; }
systemctl restart nftables
phone phonectl data on >/dev/null && systemctl restart nftables && until_ 15 data 'd["on"]' && configured \
  && pass "nftables restarted: data reconnects under the new rules" || { fail "nftables restart"; phone phonectl data status --json; }
# KillMode=mixed: the stop signals modem.py only (with the whole group signalled, a
# monitor could die first and be the reason); it ends its two monitors itself, at once.
MAIN=$(systemctl show -p MainPID --value lpl-mobile-data); MON=$(pgrep -P "$MAIN" -f ' monitor' | xargs)
T0=$(date +%s)
systemctl stop nftables
off && clean && data '"firewall" in d["ended"]' \
  && [ "$(systemctl show -p KillMode --value lpl-mobile-data)" = mixed ] && [ "$(wc -w <<<"$MON")" = 2 ] \
  && ! ps -p "${MON// /,}" >/dev/null && [ $(($(date +%s) - T0)) -lt 10 ] \
  && pass "nftables stopped: data is off before the rules are gone; modem.py alone was signalled, its monitors ended" \
  || { fail "nftables stop"; phone phonectl data status --json; echo "monitors before: '$MON'"; ps -o pid,args -p "${MON// /,}"; }
J=$(journalctl -b -q --no-pager -u lpl-mobile-data -u nftables -o cat | tail -n 20)
[ "$(grep -n 'Stopped lpl-mobile-data' <<<"$J" | tail -n 1 | cut -d: -f1)" -lt "$(grep -n 'Stopped nftables' <<<"$J" | tail -n 1 | cut -d: -f1)" ] \
  || fail "stop order: mobile data before nftables"
systemctl restart nftables

# roaming
set_ registration 5; N=$(connects)
modem 'd["roaming"] is True' && ! phone phonectl data on 2>/tmp/lpl-data.out && grep -q 'data roaming is off' /tmp/lpl-data.out \
  && [ "$(connects)" = "$N" ] && data 'd["why"] == "roaming"' && pass "roaming, roaming off: data on refused, nothing connected" || { fail "roaming refusal"; cat /tmp/lpl-data.out; }
phone phonectl data roaming on >/dev/null && phone phonectl data on >/dev/null \
  && tail -n 1 $LOG | grep -q 'allow-roaming=True' && data 'd["on"] and d["roaming_allowed"]' \
  && pass "data roaming on: connects while roaming" || fail "roaming on"
! phone phonectl data roaming off >/tmp/lpl-data.out 2>&1 && off && clean && grep -q 'data roaming is off' /tmp/lpl-data.out \
  && pass "data roaming off while roaming with data on: off" || { fail "roaming off while on"; cat /tmp/lpl-data.out; }
set_ registration 1; phone phonectl data on >/dev/null && tail -n 1 $LOG | grep -q 'allow-roaming=False' && set_ registration 5
until_ 8 off && clean && data '"roaming" in d["ended"]' \
  && pass "roaming starts while data is on (roaming off): data ends" || { fail "roaming starts while on"; phone phonectl data status --json; }
set_ registration 1

phone phonectl data on >/dev/null && phone phonectl data apn other.test >/tmp/lpl-data.out && data 'd["on"] and d["apn"] == "other.test"' \
  && tail -n 1 $LOG | grep -q 'apn=other.test' && configured \
  && pass "data apn while on: reconnects with it" || { fail "apn change while on"; cat /tmp/lpl-data.out; }
phone phonectl data off >/dev/null

# failures
set_ fail 'no service'
! phone phonectl data on >/tmp/lpl-data.out 2>&1 && grep -q 'no service' /tmp/lpl-data.out && off && data '"no service" in d["ended"]' \
  && [ -z "$(systemctl list-units --failed --no-legend 'lpl-*')" ] \
  && pass "connect fails: the modem's error, off, no failed unit" || { fail "connect failure"; cat /tmp/lpl-data.out; }
set_ fail ''
set_ delay 30
phone phonectl data on >/tmp/lpl-data.out 2>&1 &
until_ 10 data 'd["connecting"]' && timeout 20 runuser -u phone -- phonectl data off >/dev/null && off
r=$?; wait
[ $r = 0 ] && ! ip -4 route show default | grep -q $L && [ -z "$(systemctl list-units --failed --no-legend 'lpl-*')" ] \
  && pass "data off while still connecting: stops it" || { fail "data off while connecting"; cat /tmp/lpl-data.out; }
set_ delay 0
ip link del $L 2>/dev/null; set_ interface wlan9
! phone phonectl data on >/tmp/lpl-data.out 2>&1 && grep -q 'unexpected interface name' /tmp/lpl-data.out && off \
  && [ -z "$(ip -o -4 addr show dev wlan9)" ] \
  && pass "a bearer on an interface the firewall opens SSH on (wlan*): refused" || { fail "interface guard"; cat /tmp/lpl-data.out; }
ip link del wlan9 2>/dev/null; set_ interface $L

# the boot-time enable (run by hand here, as lpl-modem-enable does)
boot() { env -u JOURNAL_STREAM $H boot; }
set_ state 3; boot | grep -q 'modem enabled' && tail -n 1 $LOG | grep -qx 'Enable True' \
  && set_ state -1 && boot | grep -q 'no SIM' && modem 'd["state"] == "failed" and d["failed_reason"] == "sim-missing"' \
  && ! phone phonectl data on 2>/tmp/lpl-data.out && grep -q 'no SIM' /tmp/lpl-data.out \
  && set_ state 2 && boot | grep -q 'locked' && modem 'd["sim_lock"] == "sim-pin" and d["unlock_retries"] == 3' \
  && ! phone phonectl data on 2>/tmp/lpl-data.out && grep -q 'locked' /tmp/lpl-data.out \
  && pass "boot enable: enables; no SIM / locked SIM: left alone, no failure, data on says why" \
  || { fail "boot enable states"; cat /tmp/lpl-data.out; phone phonectl modem status --json; }

# sim-pin2, which the phone's modem reports while the SIM works: no SIM lock, no notice.
# Data switched off by the user: why = "switched off"
set_ state 8; set_ unlock 3; phone phonectl data off >/dev/null; session phonectl notify dismiss --all; watcher_restart; sleep 3
modem 'd["state"] == "registered" and d["sim_lock"] is None and d["unlock_retries"] is None' \
  && data 'd["on"] is False and d["why"] == "switched off" and d["ended"] is None' \
  && phone phonectl data status | grep -qx 'mobile data: off' && ! session makoctl list | grep -q 'SIM locked' \
  && pass "sim-pin2 with a working SIM: not a SIM lock, no notice; data off: why \"switched off\"" \
  || { fail "sim-pin2 / switched off"; phone phonectl modem status --json; phone phonectl data status --json; }
set_ unlock 1

# ---------- the SIM PIN ----------
PINF=/tmp/lpl-pin
echo 73914628 > $PINF; echo 11112222 > $PINF.wrong; chmod 644 $PINF $PINF.wrong
pins() { grep -c '^SendPin ' $LOG; }
# unlock FILE: `phonectl sim unlock` on a terminal, the PIN typed from FILE
unlock() { phone python3 /tmp/pty-answers.py 'SIM PIN' "@$1" -- phonectl sim unlock; }
pkill -u phone -f '^python3 .*phonectl sms watch$'; sleep 1; rm -f $NOTICES
set_ retries 3; set_ state 2; session phonectl notify dismiss --all; watcher_restart
notices() { session makoctl list | grep -c 'SIM locked'; }
locked_note() { session makoctl list | grep -q 'SIM locked'; }
no_note() { ! locked_note; }
until_ 10 locked_note && watcher_restart && sleep 3 && [ "$(notices)" = 1 ] && data 'd["why"] == "SIM locked"' \
  && pass "a locked SIM: one notification \"SIM locked\", also after a watcher restart" \
  || { fail "SIM locked notification"; session makoctl list; tail -n 5 /home/phone/.cache/lpl-sms-test.log; }
json 'd["saved"] is None' < $NOTICES \
  && pass "a SIM notice alone: the SMS first run is still to come" || { fail "SMS record after a SIM notice"; cat $NOTICES; }
! phone phonectl sim unlock < $PINF 2>/tmp/lpl-data.out && grep -q 'in a terminal' /tmp/lpl-data.out \
  && ! phone sudo -n $H sim unlock <<<"12" 2>/dev/null && ! phone sudo -n $H sim unlock </dev/null 2>/dev/null && [ "$(pins)" = 0 ] \
  && pass "sim unlock: only in a terminal; a malformed PIN is never sent" || fail "sim unlock input checks"
OUT=$(unlock $PINF.wrong 2>&1); r=$?; sleep 2
[ $r = 4 ] && grep -q 'Attempts left: 3' <<<"$OUT" && grep -q 'wrong PIN; attempts left: 2' <<<"$OUT" && [ "$(pins)" = 1 ] \
  && ! grep -q 11112222 <<<"$OUT" && modem 'd["state"] == "locked" and d["unlock_retries"] == 2' \
  && pass "a wrong PIN: shows the attempts left, sent once, never retried; not echoed" || { fail "wrong PIN ($r, $(pins))"; echo "$OUT"; }
# while an unlock runs: nobody's command line holds the PIN
set_ delay 4; E=$(grep -c '^Enable True' $LOG)
unlock $PINF >/tmp/lpl-data.out 2>&1 &
python3 - $PINF > /tmp/lpl-data.scan <<'PY'
import glob, sys, time
pin = open(sys.argv[1]).read().strip().encode()
seen, leaks, end = set(), set(), time.monotonic() + 3
while time.monotonic() < end:
    for path in glob.glob("/proc/[0-9]*/cmdline"):
        try:
            line = open(path, "rb").read().replace(b"\0", b" ")
        except OSError:
            continue
        if pin in line:
            leaks.add(line)
        for name in (b"phonectl sim unlock", b"modem.py sim unlock", b"sudo -n /usr/share/lpl/modem.py"):
            if name in line:
                seen.add(name)
    time.sleep(0.02)
print(f"seen={len(seen)} leaks={len(leaks)}", *leaks)
PY
wait $!; r=$?; set_ delay 0
grep -qx 'seen=3 leaks=0' /tmp/lpl-data.scan && pass "the PIN in no command line (/proc/*/cmdline) while phonectl, sudo and the helper run" \
  || { fail "PIN visibility"; cat /tmp/lpl-data.scan; }
enabled_again() { [ "$(grep -c '^Enable True' $LOG)" -gt "$E" ]; }
[ $r = 0 ] && grep -q 'SIM unlocked' /tmp/lpl-data.out && ! grep -q 73914628 /tmp/lpl-data.out && [ "$(pins)" = 2 ] \
  && until_ 20 enabled_again && until_ 10 modem 'd["state"] != "locked" and d["sim_lock"] is None' \
  && until_ 10 no_note \
  && pass "the right PIN: unlocked, the modem enabled, the notification gone" \
  || { fail "right PIN ($r, $(pins))"; cat /tmp/lpl-data.out $LOG; }
journalctl -b -q --no-pager | grep -qFf $PINF; a=$?
journalctl -b -q --no-pager | grep -q 'COMMAND=/usr/share/lpl/modem.py sim unlock'; b=$?
[ $a != 0 ] && [ $b = 0 ] && pass "the journal: sudo logged the command, the PIN nowhere" || fail "PIN in the journal ($a $b)"
# never the last attempt: a wrong PIN with 2 left, then phonectl and the helper refuse
set_ retries 2; set_ state 2; OUT=$(unlock $PINF.wrong 2>&1); r=$?
[ $r = 4 ] && grep -q 'wrong PIN; attempts left: 1' <<<"$OUT" && [ "$(pins)" = 3 ] \
  && pass "two attempts left: sim unlock still sends the PIN" || { fail "sim unlock with 2 left ($r, $(pins))"; echo "$OUT"; }
# refused MESSAGE: both ways in say it (the helper exit 3), and nothing is sent
last_refused() {
  local out r
  out=$(unlock $PINF 2>&1) && return 1
  grep -q "$1" <<<"$out" && ! grep -q 'SIM PIN (' <<<"$out" || { echo "$out"; return 1; }
  out=$(phone sudo -n $H sim unlock < $PINF 2>&1); r=$?
  [ $r = 3 ] && grep -q "$1" <<<"$out" && [ "$(pins)" = 3 ] || { echo "$r $(pins) $out"; return 1; }
}
last_refused 'one try left: unlock it in another phone' && modem 'd["state"] == "locked" and d["unlock_retries"] == 1' \
  && pass "one attempt left: refused by phonectl (no PIN asked) and by the helper, nothing sent" \
  || fail "sim unlock with one attempt left"
set_ retries -1
last_refused "doesn't say how many tries are left" \
  && pass "attempts left not reported: refused, nothing sent" || fail "sim unlock with unknown attempts"
set_ state 8; set_ retries 3
! unlock $PINF >/tmp/lpl-data.out 2>&1 && grep -q "doesn't ask for a PIN" /tmp/lpl-data.out && [ "$(pins)" = 3 ] \
  && set_ retries 0 && set_ state 2 && until_ 10 sh -c 'grep -q "sim-puk" '$NOTICES && [ "$(notices)" = 1 ] \
  && ! unlock $PINF >/tmp/lpl-data.out 2>&1 && grep -q PUK /tmp/lpl-data.out \
  && ! phone sudo -n $H sim unlock < $PINF 2>/dev/null && [ "$(pins)" = 3 ] \
  && pass "no PIN asked for, or a PUK: refused, nothing sent" || { fail "sim unlock refusals"; cat /tmp/lpl-data.out; }
rm -f $PINF.wrong /tmp/lpl-data.scan
# after every way data ended above (off, drops, firewall gone or stopped, roaming, ...):
# no monitor of the data service is left (KillMode=mixed: modem.py ends them itself)
! pgrep -af '^/usr/(s)?bin/(ip -o monitor|nft monitor)' \
  && pass "no ip / nft monitor left after data ended" || fail "monitors left behind by the data service"

[ $FAILED = 0 ]
