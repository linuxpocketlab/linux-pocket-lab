#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# The maintainers' pre-push hook (scripts/pre-push-deny.py), on the host, against a
# throwaway repository: a bare "origin", a clone with the hook, and a second clone without
# it that stands in for GitHub (its merge commits carry GitHub's committer address).
# Prints PASS/FAIL lines; exit 1 if any check failed. Run by make test.
HOOK=$(realpath "$(dirname "$0")/../scripts/pre-push-deny.py")
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
FAILED=0
pass() { echo "PASS  pre-push hook: $1"; }
fail() { echo "FAIL  pre-push hook: $1"; FAILED=1; }
ME=maintainer@users.noreply.example
export LPL_DENY_FILE=$T/deny.txt GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
echo "private-value-1234" > "$LPL_DENY_FILE"
q() { "$@" >/dev/null 2>&1; }
[ -x "$HOOK" ] || { fail "$HOOK is executable (git skips a hook that isn't)"; exit 1; }

q git init -q --bare -b main "$T/origin.git"
q git clone -q "$T/origin.git" "$T/me"
q git clone -q "$T/origin.git" "$T/github"
cd "$T/me" || exit 1
git config user.name Maintainer; git config user.email $ME; git config lpl.email $ME
ln -s "$HOOK" .git/hooks/pre-push
c() { echo "$1" >> file; git add file; git commit -q -m "$1" "${@:2}"; }

c one && q git push -q origin main && pass "a clean commit on main is pushed" || fail "a clean commit on main is pushed"
q git checkout -q -b topic && c two && q git push -q -u origin topic \
  && pass "a new branch with clean commits is pushed" || fail "a new branch with clean commits is pushed"

# GitHub merges something into main: committer GitHub's address
cd "$T/github" && git config user.name Maintainer && git config user.email $ME \
  && q git pull -q && echo merged > other && git add other \
  && GIT_COMMITTER_EMAIL=noreply@github.com git commit -q -m "a merge (#1)" && q git push -q origin main
cd "$T/me" && q git fetch -q origin && q git rebase -q origin/main \
  && q git push -q --force-with-lease origin topic \
  && pass "a branch rebased onto main's merge commits is pushed (they are public already)" \
  || fail "a branch rebased onto main's merge commits is pushed (they are public already)"

c three && GIT_COMMITTER_EMAIL=someone@example.invalid git commit -q --amend --no-edit
git push -q origin topic 2>"$T/err" && fail "a commit with another committer address is refused" \
  || { grep -q "committer address is not lpl.email" "$T/err" \
       && pass "a commit with another committer address is refused" || fail "a commit with another committer address is refused"; }
q git reset -q --hard origin/topic
c "has private-value-1234 in it"
git push -q origin topic 2>"$T/err" && fail "a commit adding a listed value is refused" \
  || { grep -q "matches line 1" "$T/err" && pass "a commit adding a listed value is refused" \
       || fail "a commit adding a listed value is refused"; }
exit $FAILED
