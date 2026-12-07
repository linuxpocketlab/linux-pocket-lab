#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Decide whether a pull request is docs-only (ci.yml's first step; also runs by hand).
#
#   scripts/ci-scope.sh BASE HEAD        e.g. scripts/ci-scope.sh origin/main HEAD
#
# Looks at `git diff --no-renames --name-only BASE...HEAD` (what HEAD changed since it
# branched off BASE; a rename counts as both its old and its new path). Docs-only: every
# changed file is a *.md file or under docs/, and none is under image/ (the agent manual and
# everything else there goes into the image and is tested). No changed files: full.
# docs/architecture/ counts as docs; ci runs docs/architecture/check.py on the docs-only path.
# Prints the decision and, on GitHub Actions, writes full=true|false to $GITHUB_OUTPUT.
set -euo pipefail

[ $# -eq 2 ] || { echo "usage: $0 BASE HEAD" >&2; exit 2; }
files=$(git diff --no-renames --name-only "$1...$2")

full=false
reason=""
if [ -z "$files" ]; then
  full=true; reason="no changed files"
else
  while IFS= read -r f; do
    case "$f" in
      image/*)        full=true; reason="$f (under image/)"; break ;;
      docs/*|*.md)    ;;
      *)              full=true; reason="$f (not documentation)"; break ;;
    esac
  done <<< "$files"
fi

n=$(printf '%s\n' "$files" | grep -c . || true)
if [ "$full" = true ]; then
  msg="ci scope: full run ($n changed file(s); first that needs it: $reason)"
else
  msg="ci scope: docs-only ($n changed file(s)): image build and make test skipped"
fi
echo "$msg"
if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "full=$full" >> "$GITHUB_OUTPUT"
  echo "$msg" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
fi
