#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Git pre-push hook for maintainers: refuse a push that adds a private value, or whose
# commits carry an e-mail address other than the maintainer's public one.
#
# Reads a private, git-ignored list (default: out/publish-deny.txt of the main clone; one
# fixed string per line, case ignored, blank lines and lines starting with "#" skipped;
# LPL_DENY_FILE overrides). For every commit the push sends that the remote doesn't have
# yet, it checks the lines the commit adds (its diff), new file names and its message. Not
# checked against the list: "Signed-off-by:" lines, and "Co-authored-by:" lines with the
# allowed address or Claude's, which carry the maintainer's name on purpose (DCO). A hit
# names the commit, the file and the list's line number, never the value itself, and the
# push stops. No list: a warning, and the push goes ahead.
#
# Author and committer: the only address allowed is `git config lpl.email` (the
# maintainer's GitHub no-reply address; GitHub's squash merges are made on GitHub and are
# not pushed from here). Any other address stops the push; so does lpl.email not set.
#
# Install (CONTRIBUTING.md, "Maintainers"): ln -s ../../scripts/pre-push-deny.py .git/hooks/pre-push
#   and: git config lpl.email <your GitHub no-reply address>
# Check a range by hand: scripts/pre-push-deny.py --range origin/main..HEAD
# Skip once (only if a hit is a false alarm): git push --no-verify
import os
import subprocess
import sys

ZERO = "0" * 40
CLAUDE = "noreply@anthropic.com"     # Co-Authored-By trailer of the agents (AGENTS.md)


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True,
                          text=True, errors="replace").stdout


def allowed_email():
    out = subprocess.run(["git", "config", "--get", "lpl.email"], capture_output=True,
                         text=True).stdout.strip()
    return out.casefold() or None


def bad_identities(commit, allowed):
    """Author / committer fields whose address isn't the allowed one (never printed)."""
    fields = git("show", "-s", "--format=%ae%n%ce", commit).splitlines()
    return [name for name, addr in zip(("author", "committer"), fields)
            if addr.strip().casefold() != allowed]


def trailer_ok(line, allowed):
    """A Signed-off-by line, or a Co-authored-by line with the allowed or Claude's address."""
    low = line.lower()
    if low.startswith("signed-off-by:"):
        return True
    return low.startswith("co-authored-by:") and any(
        a and f"<{a}>" in low for a in (allowed, CLAUDE))


def label(commit, entries):
    """Short hash and subject; the subject withheld if it contains a listed value."""
    h, subject = git("show", "-s", "--format=%h%n%s", commit).split("\n", 1)
    if any(v in subject.casefold() for _, v in entries):
        subject = "(subject withheld: it contains a listed value)"
    return f"{h} {subject.strip()}"


def deny_list():
    path = os.environ.get("LPL_DENY_FILE")
    if not path:
        common = os.path.abspath(git("rev-parse", "--git-common-dir").strip())
        path = os.path.join(os.path.dirname(common), "out", "publish-deny.txt")
    if not os.path.isfile(path):
        return path, None
    entries = []
    with open(path, encoding="utf-8", errors="replace") as f:
        for n, line in enumerate(f, 1):
            value = line.rstrip("\n").strip()
            if value and not value.startswith("#"):
                entries.append((n, value.casefold()))
    return path, entries


def commits_to_check(stdin_lines, remote):
    """The commits this push sends that the remote has no ref for yet."""
    commits = []
    for line in stdin_lines:
        parts = line.split()
        if len(parts) != 4:
            continue
        _local_ref, local_sha, _remote_ref, remote_sha = parts
        if local_sha == ZERO:                      # deleting a remote branch
            continue
        # what no remote ref has: a branch rebased onto main carries main's merge commits
        # (committer: GitHub's address), public already, not to be checked again
        spec = [local_sha, "--not", f"--remotes={remote}"]
        if remote_sha != ZERO:
            spec.append(remote_sha)                # also if the tracking ref is stale
        for c in git("rev-list", *spec).split():
            if c not in commits:
                commits.append(c)
    return commits


def hits_in(commit, entries, allowed=None):
    found = []
    def check(where, text):
        low = text.casefold()
        for n, value in entries:
            if value in low:
                found.append((where, n))
    message = git("show", "-s", "--format=%B", commit).splitlines()
    check("message", "\n".join(l for l in message if not trailer_ok(l, allowed)))
    path = "?"
    diff = git("show", "--format=", "-U0", "--no-color", "--no-ext-diff",
               "--no-renames", commit)
    for line in diff.splitlines():
        if line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else line[4:]
        elif line.startswith("+"):
            check(path, line[1:])
        elif line.startswith("diff --git "):
            path = line.split(" b/", 1)[-1]    # a new file's name, before its "+++"
            check(f"file name {path}", path)
    return found


def main():
    path, entries = deny_list()
    allowed = allowed_email()
    if len(sys.argv) >= 3 and sys.argv[1] == "--range":
        commits = git("rev-list", sys.argv[2]).split()
    else:
        remote = sys.argv[1] if len(sys.argv) > 1 else "origin"
        commits = commits_to_check(sys.stdin.read().splitlines(), remote)
    bad = 0
    if allowed is None:
        if commits:
            print("pre-push-deny: git config lpl.email is not set (your GitHub no-reply "
                  "address): author and committer can't be checked", file=sys.stderr)
            bad = 1
    else:
        for c in commits:
            for field in bad_identities(c, allowed):
                print(f"pre-push-deny: {label(c, entries or [])}: {field} address is not lpl.email",
                      file=sys.stderr)
                bad = 1
    if entries is None:
        print(f"pre-push-deny: warning: no {path}, private values not checked", file=sys.stderr)
        entries = []
    for c in commits:
        seen = set()
        for where, n in hits_in(c, entries, allowed):
            if (where, n) in seen:
                continue
            seen.add((where, n))
            if any(v in where.casefold() for _, v in entries):
                where = "(file name withheld: it contains a listed value)"
            print(f"pre-push-deny: {label(c, entries)}: {where}: matches line {n} of {path}",
                  file=sys.stderr)
            bad = 1
    if bad:
        print("pre-push-deny: push refused. Take the value out, or set the address "
              "(git commit --amend --reset-author, or rebase), then push again.",
              file=sys.stderr)
    return bad


if __name__ == "__main__":
    sys.exit(main())
