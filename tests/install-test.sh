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

install() { TERM_PROGRAM=${TERMINAL_NOW:-} SHELL=${SHELL_NOW:-/bin/zsh} ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --dry-run "$@" 2>&1; }
check() { case $2 in *"$3"*) ok "$1" ;; *) bad "$1 (missing: $3)" ;; esac; }
check_not() { case $2 in *"$3"*) bad "$1 (found: $3)" ;; *) ok "$1" ;; esac; }

out=$(install)
check "default: names every extra left out" "$out" "Not installed: ponytail,adhd,hallmark,marketing,byebye,paste-preview,dev-servers."
check "default: prints the command that adds them" "$out" "--update --with ponytail,adhd,hallmark,marketing,byebye,paste-preview,dev-servers"
check "default: installs the core" "$out" "install superpowers@claude-plugins-official"
check_not "default: installs no extra" "$out" "install hallmark@hallmark"
for mod in byebye paste-preview dev-servers; do check_not "default: leaves $mod out" "$out" "install $mod"; done

out=$(install --with 'adhd, hallmark')
check "a space after the comma keeps the second name" "$out" "install hallmark@hallmark"
check "adhd is switched on, not just installed" "$out" "touch $T/home/.claude/.i-have-adhd-always"
check "names only the extras left out" "$out" "Not installed: ponytail,marketing,byebye,paste-preview,dev-servers."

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
  check "$flag with an empty list changes nothing" "$(install $flag '')" "Not installed: ponytail,adhd,hallmark,marketing,byebye,paste-preview,dev-servers."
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
for mod in byebye paste-preview dev-servers; do check "$mod installs from this repo's marketplace" "$(install --with $mod)" "install $mod@claude-workflows"; done

# Profiles can share one plugins folder: a plugin is then installed, but off in the profile that never chose it.
printf '[\n  {\n    "id": "byebye@claude-workflows",\n    "enabled": false\n  },\n  {\n    "id": "workflows@claude-workflows",\n    "enabled": true\n  }\n]\n' >"$T/plugins.json"
check "--with switches on a plugin another profile installed" "$(install --update --with byebye)" "plugin enable byebye@claude-workflows"
check_not "a plugin that is on is not switched on again" "$(install --update --with byebye)" "enable workflows"
check_not "--update leaves a plugin off if they switched it off" "$(install --update)" "plugin enable"
check_not "--without leaves it off" "$(install --without byebye)" "plugin enable"
sed 's/true/false/' "$T/plugins.json" >"$T/off.json"; mv "$T/off.json" "$T/plugins.json"
check_not "--update leaves workflows off if they switched it off" "$(install --update)" "plugin enable"
check "a first setup switches on workflows" "$(install)" "plugin enable workflows@claude-workflows"

# Real runs from here: --without all needs no network, and the stub `claude` does nothing.
rm -rf "$T/home/.claude"; local_md=$T/home/.claude/workflows.local.md
real() { TERM_PROGRAM=${TERMINAL_NOW:-} SHELL=${SHELL_NOW:-/bin/zsh} ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --without all "$@" 2>&1; }
real --dry-run >/dev/null; [ ! -e "$local_md" ] && ok "a dry run writes no house rules" || bad "a dry run wrote $local_md"
out=$(real)
check "house rules: a new install tells the user they are on" "$out" "House rules are on"
for rule in "Never credit" "Don't agree by default" "Keep replies short"; do check "house rules: on by default: $rule" "$(cat "$local_md")" "- $rule"; done
grep -v 'Keep replies short' "$local_md" >"$T/edited" && cat "$T/edited" >"$local_md"
real --update >/dev/null; cmp -s "$T/edited" "$local_md" && ok "house rules: an update leaves a removed rule out" || bad "house rules: an update changed the file"
printf '# Mine\n\n## Conventions\n- tabs' >"$local_md"; real --update >/dev/null
check "house rules: an update adds them for people who never had them" "$(cat "$local_md")" "- Never credit"
check "house rules: adding them keeps what was there" "$(cat "$local_md")" "# Mine

## Conventions
- tabs
"

# Image preview: Rex needs a setting in place before Claude Code starts, the other terminals don't.
preview() { TERM_PROGRAM=${TERMINAL_NOW:-} SHELL=${SHELL_NOW:-/bin/zsh} ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --update --with paste-preview "$@" 2>&1; }
forced() { env -i HOME="$T/home" TERM_PROGRAM="$2" "$1" -c ". '$3'; echo \"[\$CLAUDE_CODE_FORCE_TERMINAL_IMAGES]\""; }
zshenv=$T/home/.zshenv
preview --terminal ghostty,kitty >/dev/null; [ ! -e "$zshenv" ] && ok "preview: kitty and Ghostty change no shell file" || bad "preview: wrote $zshenv without Rex"
real --terminal rex >/dev/null; [ ! -e "$zshenv" ] && ok "preview: Rex without the preview changes no shell file" || bad "preview: wrote $zshenv without the preview"
printf 'export MINE=1' >"$zshenv"
preview --terminal rex --dry-run >/dev/null; check "preview: a dry run changes no shell file" "$(cat "$zshenv")#" "export MINE=1#"
check "preview: Rex tells the user to open a new tab" "$(preview --terminal kitty,rex)" "new Rex tab"
check "preview: keeps what was in the file" "$(cat "$zshenv")" "export MINE=1
"
check "preview: on in Rex" "$(forced sh rex "$zshenv")" "[1]"
check "preview: off in other terminals" "$(forced sh Apple_Terminal "$zshenv")" "[]"
preview --terminal rex >/dev/null; [ "$(grep -c 'claude-workflows: end' "$zshenv")" = 1 ] && ok "preview: a second run adds nothing" || bad "preview: the lines were added twice"
rm "$zshenv"; TERMINAL_NOW=rex preview >/dev/null; check "preview: Rex is noticed without --terminal" "$(cat "$zshenv")" "FORCE_TERMINAL_IMAGES=1"
touch "$T/home/.profile"; SHELL_NOW=/bin/bash preview --terminal rex >/dev/null
check "preview: bash uses the profile it already reads" "$(forced bash rex "$T/home/.profile")" "[1]"
check "preview: an unknown shell is left to Claude" "$(SHELL_NOW=/bin/fish preview --terminal rex)" "startup file of /bin/fish"
out=$(install --terminal iterm); code=$?
[ $code = 2 ] && ok "--terminal: an unknown name exits 2" || bad "--terminal: an unknown name exited $code"

# Claude Code refuses a mod when it is too old for it.
for mod in byebye paste-preview dev-servers; do
  printf '#!/bin/sh\n[ "$2 $3" = "install %s@claude-workflows" ] && exit 1\nexit 0\n' "$mod" >"$T/bin/claude"
  out=$(HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --update --with "$mod" 2>&1); code=$?
  [ $code = 0 ] && ok "a refused $mod doesn't stop the install" || bad "a refused $mod exited $code"
  check "a refused $mod is reported" ",$(printf '%s' "$out" | sed -n 's/^! Not installed: \(.*\)\. Tell.*/\1/p')," ",$mod,"
done

# With a fixed version, `claude plugin update` keeps the old files until someone raises it. Without one, every commit is an update.
for p in workflows byebye paste-preview dev-servers; do
  grep -q '"version"' "$(dirname "$INSTALL")/../plugins/$p/.claude-plugin/plugin.json" && bad "$p: a fixed version blocks updates" || ok "$p: no fixed version, so updates arrive"
done

exit $fail
