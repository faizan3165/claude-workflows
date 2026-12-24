#!/usr/bin/env bash
# Installs for real into the current HOME, from this checkout. For throwaway machines only.
set -euo pipefail
[ -n "${CI:-}" ] || { echo "This changes your own Claude Code setup. Set CI=1 with a throwaway HOME to run it." >&2; exit 2; }
cd "$(dirname "$0")/.."
export CLAUDE_WORKFLOWS_SOURCE=$PWD
config=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
bash setup/install.sh --with byebye --without superpowers,mattpocock,taste-skill,diagram-design,ui-ux-pro-max,security-audit --auto-update on
again=$(bash setup/install.sh --update)
echo "$again"
echo "== Checks"
plugins=$(claude plugin list --json)
for name in workflows byebye; do grep -q "\"$name@claude-workflows\"" <<<"$plugins"; echo "ok   $name is installed"; done
[ -L "$config/skills/impeccable" ]; echo "ok   the linked skill is a link"
[ -f "$config/skills/impeccable/SKILL.md" ]; echo "ok   the linked skill can be read"
[ -f "$config/skills/graphify/SKILL.md" ] || ! command -v uv pipx >/dev/null; echo "ok   graphify is there if uv or pipx is"
grep -q '"autoUpdate": true' "$config/settings.json"; echo "ok   automatic updates are on"
[ "$(grep -c 'claude-workflows:start' "$config/CLAUDE.md")" = 1 ]; echo "ok   one block in CLAUDE.md after two runs"
! grep -q 'left untouched' <<<"$again"; echo "ok   a second run updates the linked skill"
hook=$(find "$config/plugins/cache" -name route-prompt.sh | head -1)
echo '{"prompt":"fix this"}' | bash "$hook" | grep -q 'Routing:'; echo "ok   the installed routing reminder runs"
