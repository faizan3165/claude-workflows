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

NOJQ=$(mktemp -d)
for t in bash dirname sed sort paste grep wc tr find readlink cksum awk git cat head cut; do ln -s "$(command -v "$t")" "$NOJQ/$t"; done
out=$(PATH=$NOJQ scan --repo "$ROOT/tests/fixtures/repo" --clone "$ROOT"); code=$?
rm -rf "$NOJQ"
[ "$code" = 0 ] && ok "without jq: exits 0" || bad "without jq: exit $code"
for s in PLUGINS HOOKS MCP ROUTING; do
  case $out in *"NEEDS_JQ $s"*) ok "without jq: NEEDS_JQ $s" ;; *) bad "without jq: no NEEDS_JQ $s" ;; esac
done
case $out in *"CLAUDE_MD ~/.claude/CLAUDE.md 3"*) ok "without jq: CLAUDE_MD still scanned" ;; *) bad "without jq: CLAUDE_MD missing" ;; esac

for f in "$H/.claude/settings.json" "$H/.claude.json" "$H/.claude-work/rules/commits.md" "$ROOT/tests/fixtures/repo/HANDOFF.md"; do
  shown=$(scan show "$f")
  no_secrets "show ${f#"$ROOT"/}" "$shown"
  case $shown in *'[REDACTED:'*) ok "show ${f#"$ROOT"/} marks what it hid" ;; *) bad "show ${f#"$ROOT"/} masked nothing" ;; esac
done
[ "$(scan show "$H/.claude-work/rules/commits.md" | grep -o '\[REDACTED:' | wc -l | tr -d ' ')" = 2 ] && ok "show masks both secrets on one line" || bad "show missed a secret on a shared line"
scan show "$H/nope" >/dev/null 2>&1; [ $? = 2 ] && ok "show of a missing file exits 2" || bad "show of a missing file did not exit 2"
case $out1 in *gone-skill*) bad "a stale decision printed a line" ;; *) ok "a stale decision prints nothing" ;; esac

exit $fail
