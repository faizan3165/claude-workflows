#!/usr/bin/env bash
# Runs scan.sh against the fake setup in tests/fixtures and checks its output.
set -u
export MSYS=winsymlinks:nativestrict # Git Bash copies instead of linking without this
cd "$(dirname "$0")/.."
ROOT=$PWD
SCAN=$ROOT/plugins/workflows/skills/audit-setup/scan.sh
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
# A copy outside this repo, so git tracking of the fixture itself never shows up in the output.
cp -R tests/fixtures "$T/"
H=$T/fixtures/home
REPO_FIX=$T/fixtures/repo
SECRETS="FAKE-SECRET-VALUE-123 sk-FAKEFAKEFAKEFAKEFAKEFAKE FAKEawsSECRET1234567890 sk_live_FAKE1234567890abcd FAKEdbpass123 FAKEeyJhbGciOiJIUzI1NiJ9 AIzaFAKEFAKEFAKEFAKEFAKEFAKEFAKEFAKE12 FAKEjwtTOKEN123456789 horse FAKEb3BlbnNzaC1rZXktdjEAAAAA FAKEhookKEY12345 FAKEaliasKEY123 ghp_FAKEFAKEFAKEFAKEFAKEFAKE"
fail=0
ok() { echo "ok - $1"; }
bad() { echo "not ok - $1"; fail=1; }
scan() { HOME=$H CLAUDE_CONFIG_DIR=$H/.claude bash "$SCAN" "$@"; }
no_secrets() { for s in $SECRETS; do case $2 in *"$s"*) bad "$1 prints a secret value"; return; esac; done; ok "$1 prints no secret value"; }

out1=$(scan --repo "$REPO_FIX" --clone "$ROOT")
out2=$(scan --repo "$REPO_FIX" --clone "$ROOT")
if diff -u tests/expected/scan.txt <(printf '%s\n' "$out1" | sed 's#-> /[a-z]/nonexistent#-> /nonexistent#'); then ok "output matches tests/expected/scan.txt"; else bad "output differs from tests/expected/scan.txt"; fi
[ "$out1" = "$out2" ] && ok "two runs are identical" || bad "two runs differ"
no_secrets "scan" "$out1"

NOJQ=$(mktemp -d)
for t in bash dirname sed sort paste grep wc tr find readlink cksum awk git cat head cut; do printf '#!/bin/sh\nexec "%s" "$@"\n' "$(command -v "$t")" >"$NOJQ/$t"; chmod +x "$NOJQ/$t"; done
out=$(PATH=$NOJQ scan --repo "$REPO_FIX" --clone "$ROOT"); code=$?
rm -rf "$NOJQ"
[ "$code" = 0 ] && ok "without jq: exits 0" || bad "without jq: exit $code"
for s in PLUGINS HOOKS MCP ROUTING; do
  case $out in *"NEEDS_JQ $s"*) ok "without jq: NEEDS_JQ $s" ;; *) bad "without jq: no NEEDS_JQ $s" ;; esac
done
case $out in *"CLAUDE_MD ~/.claude/CLAUDE.md 3"*) ok "without jq: CLAUDE_MD still scanned" ;; *) bad "without jq: CLAUDE_MD missing" ;; esac
for want in "MANAGED_BLOCK ~/.claude NOT_INSTALLED_YET" "LOCAL_IMPORT ~/.claude-work NOT_INSTALLED_YET"; do
  case $out in *"$want"*) ok "without jq: $want" ;; *) bad "without jq: missing '$want'" ;; esac
done
case $out1 in *"app.route"*) bad "an @line inside a code block was read as an import" ;; *) ok "@lines inside code blocks are not imports" ;; esac

for f in "$H/.claude/settings.json" "$H/.claude.json" "$H/.claude-work/rules/commits.md" "$REPO_FIX/HANDOFF.md" "$REPO_FIX/secret-shapes.md" "$REPO_FIX/.claude/settings.json"; do
  shown=$(scan show "$f")
  no_secrets "show ${f#"$T"/}" "$shown"
  case $shown in *'[REDACTED:'*) ok "show ${f#"$T"/} marks what it hid" ;; *) bad "show ${f#"$T"/} masked nothing" ;; esac
done
shapes=$(scan show "$REPO_FIX/secret-shapes.md")
for keep in '${OPENAI_API_KEY}' /usr/local/bin/key-helper 'Some Person' '"outputTokens": 123456' '"tengu_compass_dial": false' '"tengu_sage_compass": {"on": true}'; do
  case $shapes in *"$keep"*) ok "show leaves $keep alone" ;; *) bad "show masked $keep" ;; esac
done

until_done() { # run a command for at most 3 seconds; prints its exit code, or "hung"
  "$@" >/dev/null 2>&1 & local pid=$! i=0
  while kill -0 "$pid" 2>/dev/null; do
    [ $i -ge 30 ] && { kill "$pid" 2>/dev/null; echo hung; return; }
    sleep 0.1; i=$((i + 1))
  done
  wait "$pid"; echo $?
}
[ "$(until_done scan --repo)" = 2 ] && ok "--repo without a folder exits 2" || bad "--repo without a folder did not exit 2"
[ "$(until_done scan --repo "$T/missing")" = 2 ] && ok "--repo with a missing folder exits 2" || bad "--repo with a missing folder did not exit 2"

# A second home: settings symlinked from a committed dotfiles repo, workflows installed, a profile importing another.
E=$T/extra-home D=$T/dotfiles
mkdir -p "$D" "$E/.claude/hooks" "$E/.claude-work/skills/s one"
printf '{\n  "env": { "GH": "ghp_FAKEFAKEFAKEFAKEFAKEFAKE" },\n  "enabledPlugins": { "workflows@claude-workflows": true },\n  "hooks": { "UserPromptSubmit": [ { "hooks": [ { "type": "command", "command": "bash \\"$HOME/.claude/hooks/route-prompt.sh\\"" } ] } ] }\n}\n' > "$D/settings.json"
git -C "$D" init -q && git -C "$D" add settings.json && git -C "$D" -c user.name=t -c user.email=t@example.com commit -qm fixture
ln -s "$D/settings.json" "$E/.claude/settings.json"
touch "$E/.claude/hooks/route-prompt.sh" "$E/.claude/workflows.local.md"
printf '<!-- claude-workflows:start -->\n@workflows.local.md\n<!-- claude-workflows:end -->\n' > "$E/.claude/CLAUDE.md"
printf '{ "enabledPlugins": { "workflows@claude-workflows": true } }\n' > "$E/.claude-work/settings.json"
printf '@~/.claude/CLAUDE.md\n' > "$E/.claude-work/CLAUDE.md"
printf 'x\n' > "$E/.claude-work/skills/s one/SKILL.md"
printf 'DRIFT skill s  # prefix of another skill name\nSECRET ~/.claude/settings.json:2  # secrets cannot be muted\n' > "$E/.claude-work/workflows.audit-decisions"
mkdir -p "$T/plugin-new/hooks" "$T/plugin-old" "$E/.claude/plugins" "$E/.claude-work/plugins"
touch "$T/plugin-new/hooks/hooks.json"
printf '{ "plugins": { "workflows@claude-workflows": [ { "installPath": "%s" } ] } }\n' "$T/plugin-new" > "$E/.claude/plugins/installed_plugins.json"
printf '{ "plugins": { "workflows@claude-workflows": [ { "installPath": "%s" } ] } }\n' "$T/plugin-old" > "$E/.claude-work/plugins/installed_plugins.json"
extra=$(HOME=$E CLAUDE_CONFIG_DIR=$E/.claude bash "$SCAN")
for want in "SECRET ~/.claude/settings.json:2 github tracked" "MANAGED_BLOCK ~/.claude-work ok" "LOCAL_IMPORT ~/.claude-work ok" "ROUTE_HOOK ~/.claude duplicated" "ROUTE_HOOK ~/.claude-work outdated" "DRIFT skill s one present="; do
  case $extra in *"$want"*) ok "second home: $want" ;; *) bad "second home: missing '$want'" ;; esac
done
case $extra in *"MUTED SECRET"*) bad "a secret was muted" ;; *) ok "secrets cannot be muted" ;; esac
no_secrets "second home scan" "$extra"

SKILL_MD=$ROOT/plugins/workflows/skills/audit-setup/SKILL.md
grep -q 'mcpServers' "$SKILL_MD" && ok "skill says to read only mcpServers from .claude.json without jq" || bad "skill lets Claude read all of .claude.json without jq"
grep -q 'delete the backup' "$SKILL_MD" && ok "skill says to delete a backup holding a rotated key" || bad "skill keeps secret backups forever"
scan show "$H/nope" >/dev/null 2>&1; [ $? = 2 ] && ok "show of a missing file exits 2" || bad "show of a missing file did not exit 2"
case $out1 in *gone-skill*) bad "a stale decision printed a line" ;; *) ok "a stale decision prints nothing" ;; esac

C=$T/cycle
mkdir -p "$C/.claude"
printf '@./b.md\n' >"$C/.claude/CLAUDE.md"
printf '@./CLAUDE.md\n@./b.md\n' >"$C/.claude/b.md"
[ "$(HOME=$C CLAUDE_CONFIG_DIR=$C/.claude until_done bash "$SCAN")" = 0 ] && ok "a relative import cycle finishes within 3 seconds" || bad "a relative import cycle hangs the scan"
out=$(HOME=$C CLAUDE_CONFIG_DIR=$C/.claude bash "$SCAN")
n=$(grep -c '^IMPORT ' <<<"$out")
[ "$n" = 3 ] && ok "a relative import cycle is read once" || bad "a relative import cycle was re-read ($n imports, want 3)"
case $out in *BROKEN_IMPORT*) bad "a relative import cycle reports a broken import" ;; *) ok "a relative import cycle reports no broken import" ;; esac

exit $fail
