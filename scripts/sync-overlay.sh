#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Put this checkout's shared overlay (image/overlay/) onto a running Linux Pocket Lab
# system, keeping a backup of every file it replaces (ADR 0020):
#   sync-overlay.sh apply TARGET       TARGET: local (run on the phone) | [root@]host (SSH)
#   sync-overlay.sh rollback TARGET    undo the newest apply that isn't undone yet
#   DRY_RUN=1      apply: only list what would change
#   LPL_SSHOPTS    extra ssh options for a remote target (e.g. -o UserKnownHostsFile=...)
# Entry points: make sync-local / rollback-local; make sync|rollback TARGET=phone.
# It works as root on the target: a remote target is logged into as root (key only, host
# key checked as ssh normally does); local asks for root's password once and then runs
# this checkout's script as root.
# The firewall rules (/etc/nftables.conf, ADR 0024) don't go in with the other files:
# checked with nft -c, then loaded on trial; the target puts the previous ones back after
# 60 s unless a NEW SSH connection confirms that it still gets in. Only then is the file
# installed and enabled at boot. A local apply confirms at once (no connection to lose).
# Skipped where nftables isn't installed. LPL_FIREWALL_REVERT: seconds (tests).
# Never touched: /etc/lpl/device.conf (the device's settings). Not included: device
# overlays (image/devices/), packages, groups, enabling of new units.
# Backups on the target: /var/lib/lpl/sync-backup/TIME/ (files/ + the list of new paths).
set -euo pipefail
SELF=$(realpath "$0")
cd "$(dirname "$SELF")/.."

die() { echo "sync-overlay: $*" >&2; exit 1; }
CMD=${1:-} TARGET=${2:-}
[[ $CMD =~ ^(apply|rollback)$ && -n $TARGET && $TARGET != -* ]] \
  || die "usage: $0 apply|rollback local|[root@]host"
BACKUPS=/var/lib/lpl/sync-backup

if [ "$TARGET" = local ]; then
  on() { bash -c "$1"; }                    # run a command on the target
  copy() { rsync "$@" image/overlay/ /; }
  UNDO="make rollback-local"
else
  case "$TARGET" in
    root@*) ;;
    *@*) die "log in as root (root@HOST): the phone user's sudo asks for a password" ;;
    *) TARGET=root@$TARGET ;;
  esac
  # the user's options first (ssh keeps the first value); a phone that is away fails fast
  SSH_OPTS="${LPL_SSHOPTS:-} -o ConnectTimeout=15"
  read -ra SSH_ARGS <<< "$SSH_OPTS"
  on() { ssh "${SSH_ARGS[@]}" "$TARGET" "$1"; }
  copy() { rsync "$@" -e "ssh $SSH_OPTS" image/overlay/ "$TARGET:/"; }
  UNDO="make rollback TARGET=phone PHONE=$TARGET"
fi
FW=etc/nftables.conf
FW_HELPER=/usr/share/lpl/firewall.py
FW_REVERT=${LPL_FIREWALL_REVERT:-60}

on true || die "can't log in to $TARGET; nothing changed"
# Not on the build laptop or any other machine: it would overwrite that system's /etc.
on 'test -f /etc/lpl/device.conf && test -x /usr/local/bin/phonectl' \
  || die "$TARGET is not a Linux Pocket Lab system; nothing changed"
if [ "$TARGET" = local ] && [ "$(id -u)" != 0 ]; then      # one password for it all
  exec sudo -p "root's password (sync-overlay $CMD): " \
    env DRY_RUN="${DRY_RUN:-}" bash "$SELF" "$CMD" local
fi

as_phone() { on "runuser -l phone -c '$1'"; }

# A new SSH connection (never a shared one: an established connection stays open under
# any rules), for confirming the firewall trial.
fresh() {
  if [ "$TARGET" = local ]; then bash -c "$1"
  else ssh -o ControlMaster=no -o ControlPath=none "${SSH_ARGS[@]}" "$TARGET" "$1"; fi
}

# fw_apply CMD: load rules on trial and confirm them over a new connection. CMD runs
# `firewall.py try` on the target with the rules on its stdin (stdin of this function).
fw_apply() {
  local token rc=0
  if [ "$TARGET" = local ]; then
    token=$(on "$1")
  else      # if the new rules cut this very connection, give up on it quickly
    token=$(ssh "${SSH_ARGS[@]}" -o ServerAliveInterval=5 -o ServerAliveCountMax=3 "$TARGET" "$1")
  fi || rc=$?
  if [ "$rc" != 0 ] || [[ ! $token =~ ^[0-9a-f]{16}$ ]]; then
    echo "sync-overlay: firewall: the rules weren't loaded (if the connection broke while" \
         "loading, the target undoes them within $FW_REVERT s)" >&2
    return 1
  fi
  fresh "$FW_HELPER confirm $token" > /dev/null || rc=$?
  if [ "$rc" = 255 ] && [ "$TARGET" != local ]; then
    echo "sync-overlay: firewall: NOT confirmed, no new SSH connection got through. The" \
         "target puts the previous rules back within $FW_REVERT s." >&2
  elif [ "$rc" != 0 ]; then
    echo "sync-overlay: firewall: confirming failed (see above)" >&2
  fi
  return "$rc"
}

reload_for() {       # reload_for LIST: after the paths in LIST changed
  if grep -qE '^etc/systemd/' <<< "$1"; then on 'systemctl daemon-reload'; fi
  # journald has no reload; a restart keeps the services' log streams (fd store)
  if grep -qE '^etc/systemd/journald\.conf' <<< "$1"; then
    on 'systemctl restart systemd-journald'; echo "restarted journald"
  fi
  # message bus: who may talk to a service (e.g. ModemManager, ADR 0023)
  if grep -qE '^etc/dbus-1/' <<< "$1"; then on 'systemctl reload dbus'; echo "reloaded dbus"; fi
  # resolved keeps each link's DNS servers across a restart
  if grep -qE '^etc/systemd/resolved\.conf' <<< "$1"; then
    on 'systemctl restart systemd-resolved'; echo "restarted systemd-resolved"
  fi
  if grep -qE '^etc/ssh/' <<< "$1"; then
    on 'sshd -t && systemctl reload ssh' \
      || die "the SSH config is not valid: undo now, while this login works: $UNDO"
  fi
  # WirePlumber reads its rules at start (ADR 0026); PipeWire's client.conf needs nothing
  if grep -qE '^etc/wireplumber/' <<< "$1"; then
    as_phone 'XDG_RUNTIME_DIR=/run/user/$(id -u) systemctl --user try-restart wireplumber'
    echo "restarted WirePlumber (if it ran)"
  fi
  if grep -qE '^(etc/lpl/(sway|mako)/|etc/tmux\.conf|usr/share/lpl/(bars|quick)\.py)' <<< "$1"; then
    as_phone 'phonectl reload'; echo "reloaded sway, tmux and the bars"
  fi
}

if [ "$CMD" = rollback ]; then
  B=$(on "ls -1d $BACKUPS/*/ 2>/dev/null | grep -v '[.]undone/\$' | sort | tail -n 1")
  B=${B%/}
  [ -n "$B" ] || die "nothing to roll back (no backup in $BACKUPS)"
  echo "rolling back $B"
  if on "test -d $B/firewall"; then
    if on "test -e $B/firewall/was-off"; then      # back to how it was: off at boot
      on "systemctl disable --quiet --now nftables &&
          if [ -e $B/firewall/previous.conf ]; then cp -a $B/firewall/previous.conf /$FW
          else rm -f /$FW; fi" || die "firewall: rollback failed; nothing else changed"
      echo "firewall: switched off, as before that sync"
    else
      fw_apply "$FW_HELPER try $FW_REVERT < $B/firewall/previous.conf" \
        || die "firewall: the previous rules weren't confirmed; nothing else changed"
      echo "firewall: previous rules loaded and confirmed"
    fi
  fi
  CHANGED=$(on "cd $B && { cd files && find . ! -type d | sed 's|^[.]/||'; cd ..; cat created; }")
  on "sh -s -- $B" <<'EOF'
set -e
cd "$1/files"
find . ! -type d -exec sh -c 'for f; do cp -a --remove-destination "$f" "/${f#./}" || exit 1; done' sh {} +
# what the apply added: files first, then the folders it made (if empty now)
tac "$1/created" | while IFS= read -r p; do
  case "$p" in */) rmdir "/$p" 2>/dev/null || true ;; *) rm -f "/$p" ;; esac
done
mv "$1" "$1.undone"
EOF
  reload_for "$CHANGED"
  echo "rolled back."
  exit 0
fi

# --checksum, no -t: only real differences are copied and listed (times always differ).
# --chmod: never the checkout's modes (a 0700 checkout would lock non-root users out of /).
# sudoers files are installed one by one below: checked first, mode 0440. So are polkit
# rules: their folder belongs to polkitd where it is installed, rsync would take it over.
RSYNC=(-rlpDog --checksum --chown=root:root --chmod=u=rwX,go=rX
       --exclude=/etc/lpl/device.conf --exclude=/etc/sudoers.d --exclude=/etc/polkit-1 --exclude=__pycache__
       --exclude=/etc/nftables.conf
       '--out-format=%i %n')
PLAN=$(copy --dry-run "${RSYNC[@]}")
SUDOERS=()
for f in image/overlay/etc/sudoers.d/*; do
  [ -f "$f" ] || continue
  rel=${f#image/overlay/}
  on "cmp -s - /$rel && [ \$(stat -c %a:%U /$rel) = 440:root ]" < "$f" 2>/dev/null \
    || SUDOERS+=("$rel")
done
POLKIT=()
for f in image/overlay/etc/polkit-1/rules.d/*; do
  [ -f "$f" ] || continue
  rel=${f#image/overlay/}
  on "cmp -s - /$rel" < "$f" 2>/dev/null || POLKIT+=("$rel")
done
# the firewall: needed if the file differs, or isn't loaded and on at boot
FIREWALL='' FW_SKIPPED=''
if ! on 'test -x /usr/sbin/nft'; then
  FW_SKIPPED=1
elif ! on "cmp -s - /$FW && systemctl is-enabled --quiet nftables &&
           nft list table inet lpl >/dev/null 2>&1" < "image/overlay/$FW"; then
  FIREWALL=1
fi
[ -z "$FW_SKIPPED" ] || echo "firewall    SKIPPED: nftables is not installed on the target." \
  "As root there: apt install --no-install-recommends nftables, then sync again."
if [ -z "$PLAN" ] && [ ${#SUDOERS[@]} = 0 ] && [ ${#POLKIT[@]} = 0 ] && [ -z "$FIREWALL" ]; then
  echo "nothing to change"; exit 0
fi
[ -z "$PLAN" ] || echo "$PLAN"
for rel in "${POLKIT[@]}"; do echo "polkit      $rel"; done
for rel in "${SUDOERS[@]}"; do
  echo "sudoers     $rel"
  on 't=$(mktemp) && cat > "$t" && visudo -cqf "$t"; r=$?; rm -f "$t"; exit $r' \
    < "image/overlay/$rel" || die "$rel does not pass visudo on the target; nothing changed"
done
if [ -n "$FIREWALL" ]; then
  echo "firewall    $FW (loaded on trial: undone after $FW_REVERT s unless confirmed)"
  on 't=$(mktemp) && cat > "$t" && nft -c -f "$t"; r=$?; rm -f "$t"; exit $r' \
    < "image/overlay/$FW" || die "$FW does not pass nft -c on the target; nothing changed"
fi
if [ -n "${DRY_RUN:-}" ]; then echo "(dry run: nothing changed)"; exit 0; fi

B=$BACKUPS/$(date +%Y%m%d-%H%M%S)
on "mkdir -p $BACKUPS && mkdir $B $B/files"
# Paths that don't exist yet (rollback removes them); written first, so that an
# interrupted copy can be rolled back too.
sed -n 's/^[^ ]*+++++++++ //p' <<< "$PLAN" | on "cat > $B/created"
copy "${RSYNC[@]}" --backup --backup-dir="$B/files" >/dev/null \
  || die "copy failed; undo with: $UNDO"
on 'chmod 0755 /usr/local/bin/phonectl /usr/share/lpl/*.sh /usr/share/lpl/*.py /usr/share/lpl/hooks/*.d/*'
for rel in "${SUDOERS[@]}"; do      # after the PAM file it names; replaced in one step
  # (sudo skips names with a dot in sudoers.d, so the half-written file never counts)
  on "if [ -e /$rel ]; then mkdir -p $B/files/${rel%/*} && cp -a /$rel $B/files/$rel
      else echo $rel >> $B/created; fi &&
      cat > /etc/sudoers.d/.lpl-new && chown root:root /etc/sudoers.d/.lpl-new &&
      chmod 0440 /etc/sudoers.d/.lpl-new && mv /etc/sudoers.d/.lpl-new /$rel" \
    < "image/overlay/$rel" || die "installing $rel failed; undo with: $UNDO"
done
for rel in "${POLKIT[@]}"; do
  on "if [ -e /$rel ]; then mkdir -p $B/files/${rel%/*} && cp -a /$rel $B/files/$rel
      else mkdir -p /${rel%/*} && echo $rel >> $B/created; fi &&
      cat > /$rel.lpl-new && chown root:root /$rel.lpl-new && chmod 0644 /$rel.lpl-new &&
      mv /$rel.lpl-new /$rel" < "image/overlay/$rel" || die "installing $rel failed; undo with: $UNDO"
done
as_phone 'phonectl user init'     # the user layer, entry files (ADR 0020)
CHANGED=$(sed 's/^[^ ]* //' <<< "$PLAN")
reload_for "$CHANGED"
if [ -n "$FIREWALL" ]; then       # last: its helper and the unit's drop-in are in place
  on "mkdir $B/firewall &&
      if [ -e /$FW ]; then cp -a /$FW $B/firewall/previous.conf; fi &&
      { systemctl is-enabled --quiet nftables || touch $B/firewall/was-off; }" \
    || die "firewall: can't back up the old state; the rules are unchanged. Undo the rest: $UNDO"
  fw_apply "$FW_HELPER try $FW_REVERT" < "image/overlay/$FW" \
    || die "the other files are applied, the firewall is not. Undo: $UNDO"
  if [ "$TARGET" = local ]; then echo "firewall: loaded, on at boot"
  else echo "firewall: loaded, confirmed over a new connection, on at boot"; fi
fi
if grep -qE '^etc/systemd/system/.*\.service$' <<< "$CHANGED"; then
  echo "note: unit files changed; a new unit still needs (as root): systemctl enable NAME"
fi
echo "applied. Backup: $B (on the target)   Undo: $UNDO"
