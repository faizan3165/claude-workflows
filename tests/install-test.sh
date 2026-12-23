#!/usr/bin/env bash
# Dry-runs setup/install.sh against a stub `claude`, so it needs no network and changes nothing.
set -uo pipefail
INSTALL="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/setup/install.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

mkdir -p "$T/bin" "$T/home/.claude"
printf '#!/bin/sh\n[ "$1 $2 $3" = "plugin list --json" ] && cat "%s/plugins.json"\nexit 0\n' "$T" >"$T/bin/claude"
chmod +x "$T/bin/claude"
echo '[]' >"$T/plugins.json"

install() { HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --dry-run "$@" 2>&1; }
check() { case $2 in *"$3"*) ok "$1" ;; *) bad "$1 (missing: $3)" ;; esac; }
check_not() { case $2 in *"$3"*) bad "$1 (found: $3)" ;; *) ok "$1" ;; esac; }

out=$(install)
check "default: names every extra left out" "$out" "Not installed: ponytail,adhd,hallmark,marketing."
check "default: prints the command that adds them" "$out" "--update --with ponytail,adhd,hallmark,marketing"
check "default: installs the core" "$out" "install superpowers@claude-plugins-official"
check_not "default: installs no extra" "$out" "install hallmark@hallmark"

out=$(install --with 'adhd, hallmark')
check "a space after the comma keeps the second name" "$out" "install hallmark@hallmark"
check "adhd is switched on, not just installed" "$out" "touch $T/home/.claude/.i-have-adhd-always"
check "names only the extras left out" "$out" "Not installed: ponytail,marketing."

out=$(install --with all)
check "all installs marketing" "$out" "install marketing-skills@marketingskills"
check_not "all leaves nothing to report" "$out" "Not installed:"

out=$(install --with all --without adhd,superpowers,impeccable,graphify)
check_not "--without skips a core plugin" "$out" "superpowers"$'@'
check_not "--without skips a skill link" "$out" "pbakaus/impeccable"
check_not "--without beats --with all" "$out" "i-have-adhd"
check "--without still installs the rest" "$out" "install taste-skill@taste-skill"
check "--without reports what it left out" "$out" "Not installed: superpowers,adhd,impeccable,graphify."
check "--without all keeps the workflows plugin" "$(install --without all)" "install workflows@claude-workflows"

for flag in --with --without; do
  out=$(install $flag i-have-adhd); code=$?
  [ $code = 2 ] && ok "$flag: an unknown name exits 2" || bad "$flag: an unknown name exited $code"
  check "$flag: an unknown name is shown" "$out" "unknown name: i-have-adhd"
  check_not "$flag: an unknown name stops before installing" "$out" "plugin install"
  check "$flag without a list says so" "$(install $flag)" "$flag needs"
  check "$flag with an empty list changes nothing" "$(install $flag '')" "Not installed: ponytail,adhd,hallmark,marketing."
done

printf '[\n  {\n    "id": "workflows@claude-workflows"\n  },\n  {\n    "id": "i-have-adhd@i-have-adhd"\n  }\n]\n' >"$T/plugins.json"
mkdir -p "$T/home/.claude/skills"; ln -s /nowhere "$T/home/.claude/skills/impeccable"
check_not "an extra installed earlier is not reported" "$(install)" "ponytail,adhd"

out=$(install --update)
check "--update updates an installed plugin" "$out" "= plugin workflows@claude-workflows"
check "--update updates an installed extra" "$out" "= plugin i-have-adhd@i-have-adhd"
check "--update updates an installed skill" "$out" "pbakaus/impeccable"
check_not "--update does not bring back a declined plugin" "$out" "plugin install"
check_not "--update does not bring back a declined skill" "$out" "cloudflare/security-audit-skill"
check_not "--update leaves adhd off if they switched it off" "$out" "touch "
printf '#!/bin/sh\nexit 0\n' >"$T/bin/graphify"; chmod +x "$T/bin/graphify"
out=$(install --update)
check_not "--update ignores a graphify CLI this profile does not use" "$out" "graphify install"
check "--update lists it as not installed" "$out" "graphify"
mkdir "$T/home/.claude/skills/graphify"
check "--update updates graphify when this profile has it" "$(install --update)" "graphify install"
out=$(install --update --with diagram-design)
check "--update --with adds one piece" "$out" "install diagram-design@diagram-design"
check_not "--update --with adds only that piece" "$out" "install superpowers"

exit $fail
