#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Git pre-push hook for maintainers: refuse a push that adds a private value.
#
# Reads a private, git-ignored list (default: out/publish-deny.txt of the main clone; one
# fixed string per line, case ignored, blank lines and lines starting with "#" skipped;
# LPL_DENY_FILE overrides). For every commit the push sends that the remote doesn't have
# yet, it checks the lines the commit adds (its diff), new file names and its message. Not
# checked: author, committer and "Signed-off-by:" lines, which carry the maintainer's
# name on purpose (DCO). A hit names the commit, the file and the list's line number,
# never the value itself, and the push stops. No list: a warning, and the push goes ahead.
#
# Install (CONTRIBUTING.md, "Maintainers"): ln -s ../../scripts/pre-push-deny.py .git/hooks/pre-push
# Check a range by hand: scripts/pre-push-deny.py --range origin/main..HEAD
# Skip once (only if a hit is a false alarm): git push --no-verify
import os
import subprocess
import sys

ZERO = "0" * 40


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True,
                          text=True, errors="replace").stdout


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
        if remote_sha != ZERO:
            spec = [local_sha, "--not", remote_sha]
        else:                                      # a new branch: what no remote ref has
            spec = [local_sha, "--not", f"--remotes={remote}"]
        for c in git("rev-list", *spec).split():
            if c not in commits:
                commits.append(c)
    return commits


def hits_in(commit, entries):
    found = []
    def check(where, text):
        low = text.casefold()
        for n, value in entries:
            if value in low:
                found.append((where, n))
    message = git("show", "-s", "--format=%B", commit).splitlines()
    check("message", "\n".join(l for l in message
                                if not l.lower().startswith("signed-off-by:")))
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
    if entries is None:
        print(f"pre-push-deny: warning: no {path}, private values not checked", file=sys.stderr)
        return 0
    if len(sys.argv) >= 3 and sys.argv[1] == "--range":
        commits = git("rev-list", sys.argv[2]).split()
    else:
        remote = sys.argv[1] if len(sys.argv) > 1 else "origin"
        commits = commits_to_check(sys.stdin.read().splitlines(), remote)
    bad = 0
    for c in commits:
        seen = set()
        for where, n in hits_in(c, entries):
            if (where, n) in seen:
                continue
            seen.add((where, n))
            subject = git("show", "-s", "--format=%h %s", c).strip()
            print(f"pre-push-deny: {subject}: {where}: matches line {n} of {path}",
                  file=sys.stderr)
            bad = 1
    if bad:
        print("pre-push-deny: push refused. Take the value out (amend or rebase), then push again.",
              file=sys.stderr)
    return bad


if __name__ == "__main__":
    sys.exit(main())
