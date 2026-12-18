#!/usr/bin/env bash
# Runs scan.sh against the fake setup in tests/fixtures and checks its output.
set -u
cd "$(dirname "$0")/.."
ROOT=$PWD
H=$ROOT/tests/fixtures/home
SCAN=$ROOT/plugins/workflows/skills/audit-setup/scan.sh
SECRETS="FAKE-SECRET-VALUE-123 sk-FAKEFAKEFAKEFAKEFAKEFAKE"
fail=0
ok() { echo "ok - $1"; }
bad() { echo "not ok - $1"; fail=1; }
scan() { HOME=$H CLAUDE_CONFIG_DIR=$H/.claude bash "$SCAN" "$@"; }
no_secrets() { for s in $SECRETS; do case $2 in *"$s"*) bad "$1 prints a secret value"; return; esac; done; ok "$1 prints no secret value"; }

out1=$(scan --repo "$ROOT/tests/fixtures/repo" --clone "$ROOT")
out2=$(scan --repo "$ROOT/tests/fixtures/repo" --clone "$ROOT")
if diff -u tests/expected/scan.txt <(printf '%s\n' "$out1"); then ok "output matches tests/expected/scan.txt"; else bad "output differs from tests/expected/scan.txt"; fi
[ "$out1" = "$out2" ] && ok "two runs are identical" || bad "two runs differ"
no_secrets "scan" "$out1"

exit $fail
