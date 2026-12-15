#!/usr/bin/env bash
# Is a failing check caused by this branch, or was it already broken?
# Runs the same command here and in a throwaway checkout of the commit this branch started from.
#
# Usage: compare-base.sh [--base <ref>] [--setup '<install command>'] -- '<check command>'
#   compare-base.sh --base origin/main --setup 'pnpm install --frozen-lockfile' -- 'pnpm test'
#
# Verdict (last line) and exit code:
#   GREEN 0 · REGRESSION 1 · BOTH_RED 2 (compare the logs: the failures may differ) · INCONCLUSIVE 3
set -uo pipefail

BASE="" SETUP=""
while [ $# -gt 0 ]; do
  case $1 in
    --base) BASE=${2:-}; shift $(( $# > 1 ? 2 : 1 )) ;;
    --setup) SETUP=${2:-}; shift $(( $# > 1 ? 2 : 1 )) ;;
    -h|--help) sed -n '2,9p' "$0"; exit 0 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
CMD="$*"

verdict() { echo "VERDICT $1: $2"; exit "$3"; }
[ -n "$CMD" ] || verdict INCONCLUSIVE "no check command given" 3
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || verdict INCONCLUSIVE "not a git repo" 3
PREFIX=$(git rev-parse --show-prefix)
[ -n "$BASE" ] || BASE=$(git symbolic-ref --short refs/remotes/origin/HEAD 2>/dev/null) ||
  verdict INCONCLUSIVE "no default branch found, pass --base" 3
START=$(git merge-base HEAD "$BASE" 2>/dev/null) || verdict INCONCLUSIVE "no common commit with $BASE" 3

TMP=$(mktemp -d)
cleanup() { git -C "$ROOT" worktree remove --force "$TMP/base" >/dev/null 2>&1; }
trap cleanup EXIT
trap 'exit 130' INT TERM

echo "logs: $TMP"
CI=true bash -c "$CMD" >"$TMP/branch.log" 2>&1; HERE=$?
echo "branch: exit $HERE"
[ "$HERE" = 0 ] && verdict GREEN "passes on this branch (check the log has a real run summary)" 0
case $HERE in 126|127) verdict INCONCLUSIVE "the command could not run here" 3 ;; esac

git worktree add --detach "$TMP/base" "$START" >/dev/null 2>&1 ||
  verdict INCONCLUSIVE "could not check out $BASE" 3
cd "$TMP/base/$PREFIX" 2>/dev/null || verdict INCONCLUSIVE "this folder does not exist on $BASE" 3
if [ -n "$SETUP" ]; then
  CI=true bash -c "$SETUP" >"$TMP/setup.log" 2>&1 || verdict INCONCLUSIVE "setup failed on $BASE, see setup.log" 3
fi
CI=true bash -c "$CMD" >"$TMP/base.log" 2>&1; THERE=$?
echo "base ($BASE at ${START:0:8}): exit $THERE"
case $THERE in
  0) verdict REGRESSION "passes on $BASE, fails here" 1 ;;
  126|127) verdict INCONCLUSIVE "the command could not run on $BASE, pass --setup" 3 ;;
  *) verdict BOTH_RED "fails on both, compare branch.log and base.log: any failure only in branch.log is yours" 2 ;;
esac
