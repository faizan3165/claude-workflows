#!/usr/bin/env bash
# Dry-runs setup/install.sh against a stub `claude`, so it needs no network and changes nothing.
set -uo pipefail
export MSYS=winsymlinks:nativestrict # Git Bash copies instead of linking without this
INSTALL="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/setup/install.sh"
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }

mkdir -p "$T/bin" "$T/home/.claude"
printf '#!/bin/sh\n[ "$1 $2 $3" = "plugin list --json" ] && cat "%s/plugins.json"\nexit 0\n' "$T" >"$T/bin/claude"
chmod +x "$T/bin/claude"
printf '#!/bin/sh\nexec "%s" "$@"\n' "$(command -v git)" >"$T/bin/git"; chmod +x "$T/bin/git" # Windows keeps it outside /usr/bin
echo Darwin >"$T/os"; printf '#!/bin/sh\ncat "%s/os"\n' "$T" >"$T/bin/uname"; chmod +x "$T/bin/uname"
echo '[]' >"$T/plugins.json"

JQ_DIR=$(dirname "$(command -v jq 2>/dev/null)" 2>/dev/null)
[ -x "$JQ_DIR/jq" ] || [ -x "$JQ_DIR/jq.exe" ] || { echo "FAIL these tests need jq on PATH"; exit 1; }
install() { TERM_PROGRAM=${TERMINAL_NOW:-} SHELL=${SHELL_NOW:-/bin/zsh} ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:$JQ_DIR:/usr/bin:/bin bash "$INSTALL" --dry-run "$@" 2>&1; }
check() { case $2 in *"$3"*) ok "$1" ;; *) bad "$1 (missing: $3)"; printf '%s\n' "$2" | head -5 | sed 's/^/     got: /' ;; esac; }
check_not() { case $2 in *"$3"*) bad "$1 (found: $3)" ;; *) ok "$1" ;; esac; }

out=$(install)
check "default: names every extra left out" "$out" "Not installed: ponytail,adhd,hallmark,marketing,byebye,paste-preview,dev-servers,statusline."
check "default: prints the command that adds them" "$out" "--update --with ponytail,adhd,hallmark,marketing,byebye,paste-preview,dev-servers,statusline"
check "default: installs the core" "$out" "install superpowers@claude-plugins-official"
check_not "default: installs no extra" "$out" "install hallmark@hallmark"
for mod in byebye paste-preview dev-servers; do check_not "default: leaves $mod out" "$out" "install $mod"; done

out=$(install --with 'adhd, hallmark')
check "a space after the comma keeps the second name" "$out" "install hallmark@hallmark"
check "adhd is switched on, not just installed" "$out" "touch $T/home/.claude/.i-have-adhd-always"
check "names only the extras left out" "$out" "Not installed: ponytail,marketing,byebye,paste-preview,dev-servers,statusline."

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
  check "$flag with an empty list changes nothing" "$(install $flag '')" "Not installed: ponytail,adhd,hallmark,marketing,byebye,paste-preview,dev-servers,statusline."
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

# Only offer what works on this system.
echo Linux >"$T/os"; out=$(install --with byebye,paste-preview,dev-servers)
for mod in paste-preview dev-servers; do check "Linux: installs $mod" "$out" "install $mod@claude-workflows"; done
echo MINGW64_NT-10.0-26100 >"$T/os"; out=$(install --with all)
for mod in paste-preview dev-servers; do check_not "Windows: leaves $mod out" "$out" "install $mod"; done
check "Windows: installs goodbye mode" "$out" "install byebye@claude-workflows"
echo Darwin >"$T/os"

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
real() { TERM_PROGRAM=${TERMINAL_NOW:-} SHELL=${SHELL_NOW:-/bin/zsh} ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:$JQ_DIR:/usr/bin:/bin bash "$INSTALL" --without all "$@" 2>&1; }
real --dry-run >/dev/null; [ ! -e "$local_md" ] && ok "a dry run writes no house rules" || bad "a dry run wrote $local_md"
out=$(real)
check "house rules: a new install tells the user they are on" "$out" "house rules are on"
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
forced() { env -i PATH="$PATH" HOME="$T/home" TERM_PROGRAM="$2" "$1" -c ". '$3'; echo \"[\$CLAUDE_CODE_FORCE_TERMINAL_IMAGES]\""; }
zshenv=$T/home/.zshenv
preview --terminal ghostty,kitty,iterm >/dev/null; [ ! -e "$zshenv" ] && ok "preview: kitty, Ghostty and iTerm2 change no shell file" || bad "preview: wrote $zshenv without Rex"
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
out=$(install --terminal nope); code=$?
[ $code = 2 ] && ok "--terminal: an unknown name exits 2" || bad "--terminal: an unknown name exited $code"

# Claude Code refuses a mod when it is too old for it.
for mod in byebye paste-preview dev-servers; do
  printf '#!/bin/sh\n[ "$2 $3" = "install %s@claude-workflows" ] && exit 1\nexit 0\n' "$mod" >"$T/bin/claude"
  out=$(HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --update --with "$mod" 2>&1); code=$?
  [ $code = 0 ] && ok "a refused $mod doesn't stop the install" || bad "a refused $mod exited $code"
  check "a refused $mod is reported" ",$(printf '%s' "$out" | sed -n 's/^Not installed: \(.*\)\. Each.*/\1/p')," ",$mod,"
done

# Automatic updates: one switch in settings.json, and a no is remembered.
settings=$T/home/.claude/settings.json
printf '#!/bin/sh\nexit 0\n' >"$T/bin/claude"
auto() { HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --update "$@" 2>&1; }
declared() { printf '{\n  "env": {"KEEP": "a{b"},\n  "extraKnownMarketplaces": {\n    "other": {\n      "source": {"source": "github", "repo": "a/b"}\n    },\n    "claude-workflows": {\n      "source": {\n        "source": "github",\n        "repo": "x/y"\n      }\n    }\n  },\n  "enabledPlugins": {"workflows@claude-workflows": true}\n}\n' >"$settings"; }
rm -f "$settings"
check "auto-update: no settings file doesn't stop the install" "$(auto --auto-update on)" "== Done."
declared; cp "$settings" "$T/before.json"
check "auto-update: never asked is reported" "$(auto)" "never asked about automatic updates"
cmp -s "$settings" "$T/before.json" && ok "auto-update: nothing changes without the option" || bad "auto-update: settings changed without the option"
check "auto-update: dry run says what it does" "$(auto --auto-update on --dry-run)" "+ turn automatic updates on"
cmp -s "$settings" "$T/before.json" && ok "auto-update: a dry run changes nothing" || bad "auto-update: a dry run changed settings"
auto --auto-update on >/dev/null
sed '/"autoUpdate": true,/d' "$settings" | cmp -s - "$T/before.json" && ok "auto-update: on adds one line and keeps the rest" || bad "auto-update: on changed something else"
[ "$(grep -A1 '"claude-workflows": {' "$settings" | grep -c '"autoUpdate": true')" = 1 ] && ok "auto-update: only for this marketplace" || bad "auto-update: wrong marketplace"
ls "$settings".bak.* >/dev/null 2>&1 && ok "auto-update: settings are backed up" || bad "auto-update: no backup"
check_not "auto-update: on is not asked again" "$(auto)" "never asked"
auto --auto-update off >/dev/null
[ "$(grep -c '"autoUpdate": false' "$settings")$(grep -c '"autoUpdate": true' "$settings")" = 10 ] && ok "auto-update: off flips the same line" || bad "auto-update: off"
check_not "auto-update: a no is not asked again" "$(auto)" "never asked"
auto --auto-update maybe >/dev/null; code=$?
[ $code = 2 ] && ok "auto-update: anything but on or off exits 2" || bad "auto-update: a bad value exited $code"

# The stable branch: people who installed from main are moved over, forks and other sources are left alone.
moved() { HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache CLAUDE_WORKFLOWS_SOURCE=$1 PATH=$T/bin:/usr/bin:/bin bash "$INSTALL" --update "${@:2}" 2>&1; }
OURS=faizan3165/claude-workflows
printf '#!/bin/sh\necho "$*" >>"%s/calls"\nexit 0\n' "$T" >"$T/bin/claude"
declared; sed "s#x/y#$OURS#" "$settings" >"$T/before.json"; cp "$T/before.json" "$settings"
check "stable: dry run says it" "$(moved $OURS --dry-run)" "+ get updates from the tested stable branch"
cmp -s "$settings" "$T/before.json" && ok "stable: a dry run changes nothing" || bad "stable: a dry run changed settings"
: >"$T/calls"; out=$(moved $OURS)
check "stable: an old install is moved" "$out" "+ updates now come from the tested stable branch"
check "stable: added again from the branch" "$(cat "$T/calls")" "plugin marketplace add $OURS@stable"
sed 's/, "ref": "stable"//' "$settings" | cmp -s - "$T/before.json" && [ "$(grep -c '"ref": "stable"' "$settings")" = 1 ] && ok "stable: only the branch is added to settings" || bad "stable: settings"
check_not "stable: moved once" "$(moved $OURS)" "stable branch"
moved $OURS --auto-update on >/dev/null
[ "$(grep -c '"autoUpdate": true\|"ref": "stable"' "$settings")" = 2 ] && ok "stable: works together with auto-update" || bad "stable: with auto-update"
declared; cp "$settings" "$T/before.json"; : >"$T/calls"; moved x/y >/dev/null
cmp -s "$settings" "$T/before.json" && ok "stable: a fork's settings are left alone" || bad "stable: changed a fork's settings"
check_not "stable: a fork installs from its default branch" "$(cat "$T/calls")" "@stable"
printf '#!/bin/sh\ncase "$*" in *"marketplace add"*@stable) exit 1 ;; *"marketplace list"*) echo "\\"name\\": \\"claude-workflows\\"" ;; esac\nexit 0\n' >"$T/bin/claude"
declared; sed "s#x/y#$OURS#" "$settings" >"$T/before.json"; cp "$T/before.json" "$settings"; out=$(moved $OURS)
check "stable: a failed switch is reported" "$out" "! Could not switch to the stable branch"
check "stable: a failed switch doesn't stop the update" "$out" "== Done."
cmp -s "$settings" "$T/before.json" && ok "stable: a failed switch puts settings back" || bad "stable: settings not put back"

# --remove takes back out what the installer put in, and nothing else.
rm -rf "$T/home/.claude" "$T/cache"; mkdir -p "$T/home/.claude/skills"
remove() { TERM_PROGRAM=${TERMINAL_NOW:-} SHELL=${SHELL_NOW:-/bin/zsh} ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:$JQ_DIR:/usr/bin:/bin bash "$INSTALL" --remove "$@" 2>&1; }
printf '#!/bin/sh\n[ "$1 $2 $3" = "plugin list --json" ] && cat "%s/plugins.json"\nexit 0\n' "$T" >"$T/bin/claude"; chmod +x "$T/bin/claude"
printf '[\n  {\n    "id": "marketing-skills@marketingskills"\n  },\n  {\n    "id": "paste-preview@claude-workflows"\n  },\n  {\n    "id": "workflows@claude-workflows"\n  }\n]\n' >"$T/plugins.json"

out=$(remove marketing --dry-run)
check "--remove uninstalls the plugin" "$out" "plugin uninstall marketing-skills@marketingskills --scope user"
check_not "--remove installs nothing" "$out" "plugin install"
check_not "--remove touches only the name given" "$out" "paste-preview"
check "--remove keeps their own files" "$out" "workflows.local.md"
check "--remove says a plugin is not there" "$(remove ponytail --dry-run)" "= ponytail is not installed"
check "--remove: an unknown name exits 2" "$(remove nope --dry-run; echo "code $?")" "code 2"
check "--remove: an unknown name is shown" "$(remove nope --dry-run)" "unknown name: nope"
check "--remove does not run with --with" "$(remove marketing --with byebye; echo "code $?")" "code 2"
check "--remove does not run with --update" "$(remove marketing --update)" "runs on its own"

mkdir -p "$T/cache/claude-workflows-skills/src/pbakaus__impeccable"
ln -s "$T/cache/claude-workflows-skills/src/pbakaus__impeccable" "$T/home/.claude/skills/impeccable"
remove impeccable >/dev/null
[ -L "$T/home/.claude/skills/impeccable" ] && bad "--remove left the skill link" || ok "--remove takes out a skill link"

# A skill of their own under one of these names is never touched, however it looks.
mkdir -p "$T/mine/security-audit"; printf 'mine\n' >"$T/mine/security-audit/SKILL.md"
ln -s "$T/mine/security-audit" "$T/home/.claude/skills/security-audit"
out=$(remove security-audit)
check "--remove leaves a link of their own" "$out" "was not put there by this setup"
[ -e "$T/mine/security-audit/SKILL.md" ] && [ -L "$T/home/.claude/skills/security-audit" ] && ok "--remove keeps their own skill and its link" || bad "--remove deleted a skill of their own"
rm "$T/home/.claude/skills/security-audit"
mkdir -p "$T/home/.claude/skills/mine"; echo keep >"$T/home/.claude/skills/mine/notes.md"; echo mine >"$T/home/.claude/skills/mine/SKILL.md"
mv "$T/home/.claude/skills/mine" "$T/home/.claude/skills/ui-ux-pro-max"
out=$(remove ui-ux-pro-max)
check "--remove leaves a folder it did not make" "$out" "was not put there by this setup"
[ -e "$T/home/.claude/skills/ui-ux-pro-max/notes.md" ] && ok "--remove keeps that folder's files" || bad "--remove deleted a folder of their own"

printf 'mine before\n' >"$T/home/.claude/CLAUDE.md"
cat "$(dirname "$INSTALL")/claude-md-block.md" >>"$T/home/.claude/CLAUDE.md"
printf 'mine after\n' >>"$T/home/.claude/CLAUDE.md"
out=$(remove workflows)
check "--remove workflows uninstalls the plugin" "$out" "plugin uninstall workflows@claude-workflows"
grep -q 'claude-workflows:start' "$T/home/.claude/CLAUDE.md" && bad "--remove left the CLAUDE.md block" || ok "--remove takes out the CLAUDE.md block"
grep -q 'mine before' "$T/home/.claude/CLAUDE.md" && grep -q 'mine after' "$T/home/.claude/CLAUDE.md" && ok "--remove keeps their own lines in CLAUDE.md" || bad "--remove lost their own CLAUDE.md lines"
ls "$T/home/.claude/CLAUDE.md".bak.* >/dev/null 2>&1 && ok "--remove backs up CLAUDE.md first" || bad "--remove made no backup"

touch "$T/home/.claude/.i-have-adhd-always"
printf '[\n  {\n    "id": "i-have-adhd@i-have-adhd"\n  }\n]\n' >"$T/plugins.json"
remove adhd >/dev/null
[ -e "$T/home/.claude/.i-have-adhd-always" ] && bad "--remove left adhd switched on" || ok "--remove switches adhd off too"

printf '[\n  {\n    "id": "paste-preview@claude-workflows"\n  }\n]\n' >"$T/plugins.json"
printf 'my own line\n' >"$T/home/.zshenv"; cat "$(dirname "$INSTALL")/rex-images.sh" >>"$T/home/.zshenv"; printf 'after\n' >>"$T/home/.zshenv"
remove paste-preview >/dev/null
grep -q CLAUDE_CODE_FORCE_TERMINAL_IMAGES "$T/home/.zshenv" && bad "--remove left the Rex lines" || ok "--remove takes out the Rex lines"
grep -q 'my own line' "$T/home/.zshenv" && grep -q '^after' "$T/home/.zshenv" && ok "--remove keeps the rest of the startup file" || bad "--remove changed the rest of the startup file"

# A block whose last line is gone is left alone: cutting to the end of the file would take their own lines with it.
printf 'mine before\n' >"$T/home/.claude/CLAUDE.md"
sed '/claude-workflows:end/d' "$(dirname "$INSTALL")/claude-md-block.md" >>"$T/home/.claude/CLAUDE.md"
printf 'mine after\n' >>"$T/home/.claude/CLAUDE.md"
printf '[\n  {\n    "id": "workflows@claude-workflows"\n  }\n]\n' >"$T/plugins.json"
out=$(remove workflows)
check "--remove reports a block with no last line" "$out" "but not the last"
grep -q 'mine after' "$T/home/.claude/CLAUDE.md" && ok "--remove keeps their lines after a half block" || bad "--remove ate the lines after a half block"

# An empty list must not fall through to a normal install.
out=$(remove '' ; echo "code $?")
check "--remove with an empty list exits 2" "$out" "code 2"
check "--remove with an empty list says what it needs" "$out" "needs at least one name"
check_not "--remove with an empty list installs nothing" "$out" "plugin install"

# If Claude Code cannot say what is installed, removal stops instead of looking done.
printf '#!/bin/sh\n[ "$1 $2 $3" = "plugin list --json" ] && exit 1\nexit 0\n' >"$T/bin/claude"; chmod +x "$T/bin/claude"
out=$(remove marketing; echo "code $?")
check "--remove stops when the plugin list fails" "$out" "code 1"
check "--remove says why it stopped" "$out" "Could not ask Claude Code what is installed"
printf '#!/bin/sh\n[ "$1 $2 $3" = "plugin list --json" ] && cat "%s/plugins.json"\nexit 0\n' "$T" >"$T/bin/claude"; chmod +x "$T/bin/claude"

# Removal needs no git, and finds the Rex lines wherever an earlier run put them.
out=$(PATH=$T/nogit:/usr/bin:/bin; mkdir -p "$T/nogit"; cp "$T/bin/claude" "$T/nogit/claude"; remove ponytail 2>&1)
check_not "--remove runs without git" "$out" "missing required tool: git"
printf '[\n  {\n    "id": "paste-preview@claude-workflows"\n  }\n]\n' >"$T/plugins.json"
cat "$(dirname "$INSTALL")/rex-images.sh" >"$T/home/.bash_profile"
SHELL_NOW=/bin/bash remove paste-preview >/dev/null
grep -q CLAUDE_CODE_FORCE_TERMINAL_IMAGES "$T/home/.bash_profile" && bad "--remove missed the bash startup file" || ok "--remove finds the Rex lines in a bash profile"

# On Windows the two mods that do not work there are still named at the end.
echo MINGW64_NT-10.0-26100 >"$T/os"
check "Windows: names the mods it cannot install" "$(install --with all)" "Not installed: paste-preview,dev-servers."
echo Darwin >"$T/os"

# The status line: opt-in, follows this clone, and only ours comes out again.
rm -rf "$T/home/.claude"; mkdir -p "$T/home/.claude"; echo '[]' >"$T/plugins.json"
NO_PLUGINS=superpowers,mattpocock,taste-skill,diagram-design,impeccable,ui-ux-pro-max,security-audit,graphify,ponytail,adhd,hallmark,marketing,byebye,paste-preview,dev-servers
check_not "the status line stays out unless asked for" "$(install --without all)" "Status line"
check "--with statusline says what it writes" "$(install --with statusline --without $NO_PLUGINS --dry-run)" "writes statusLine"
settings_of() { TERM_PROGRAM= SHELL=/bin/zsh ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:$JQ_DIR:/usr/bin:/bin bash "$INSTALL" "$@" >/dev/null 2>&1; }
settings_of --with statusline --without $NO_PLUGINS
grep -q '"statusLine"' "$T/home/.claude/settings.json" && ok "--with statusline writes it into settings" || bad "--with statusline wrote nothing"
grep -q 'setup/statusline.sh' "$T/home/.claude/settings.json" && ok "it points at the script in this clone" || bad "it points somewhere else"
cp "$T/home/.claude/settings.json" "$T/settings-before"
settings_of --with statusline --without $NO_PLUGINS
cmp -s "$T/settings-before" "$T/home/.claude/settings.json" && ok "a second real run leaves settings untouched" || bad "a second real run rewrote settings"
check "a second run says it is already on" "$(install --with statusline --without $NO_PLUGINS)" "already on"
settings_of --remove statusline
grep -q '"statusLine"' "$T/home/.claude/settings.json" && bad "--remove left the status line" || ok "--remove takes the status line out"
ls "$T/home/.claude"/settings.json.bak.* >/dev/null 2>&1 && ok "--remove backs up settings first" || bad "--remove made no backup of settings"

# A status line of their own is never touched.
printf '{\n  "statusLine": {\n    "type": "command",\n    "command": "bash ~/mine.sh"\n  }\n}\n' >"$T/home/.claude/settings.json"
out=$(TERM_PROGRAM= SHELL=/bin/zsh ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/bin:$JQ_DIR:/usr/bin:/bin bash "$INSTALL" --remove statusline 2>&1)
check "--remove leaves a status line of their own" "$out" "not the one from this setup"
grep -q 'mine.sh' "$T/home/.claude/settings.json" && ok "--remove keeps their own status line" || bad "--remove deleted their status line"

printf '{\n  "statusLine": {\n    "type": "command",\n    "command": "bash ~/mine.sh"\n  }\n}\n' >"$T/home/.claude/settings.json"
out=$(install --with statusline --without $NO_PLUGINS)
check "a status line of their own is not replaced" "$out" "already shows a status line of its own"
settings_of --with statusline --without $NO_PLUGINS
grep -q 'mine.sh' "$T/home/.claude/settings.json" && ok "--with statusline keeps their own status line" || bad "--with statusline overwrote their status line"
rm -f "$T/home/.claude"/settings.json.bak.*

# A clone that moved is still ours: the installer points it here, and --remove takes it out.
printf '{"statusLine":{"type":"command","command":"bash /somewhere/else/setup/statusline.sh"}}\n' >"$T/home/.claude/settings.json"
out=$(install --with statusline --without $NO_PLUGINS)
check "a status line from another copy of the repo is adopted" "$out" "points at another copy of this repo"
settings_of --with statusline --without $NO_PLUGINS
grep -q "$(dirname "$INSTALL")/statusline.sh" "$T/home/.claude/settings.json" && ok "it is pointed at this clone" || bad "it was left pointing elsewhere"
printf '{"statusLine":{"type":"command","command":"bash /somewhere/else/setup/statusline.sh"}}\n' >"$T/home/.claude/settings.json"
settings_of --remove statusline
grep -q '"statusLine"' "$T/home/.claude/settings.json" && bad "--remove left a status line from a moved clone" || ok "--remove takes out a status line from a moved clone"
rm -f "$T/home/.claude"/settings.json.bak.*

# Windows paths: \f and \n in a folder name stay letters, home is ~, and ~/.claude is no named profile.
mkdir -p "$T/cyg"; printf '#!/bin/sh\necho C:/Users/me\n' >"$T/cyg/cygpath"; chmod +x "$T/cyg/cygpath"
draw() { printf '%s' "$1" | env -u CLAUDE_CONFIG_DIR -u COLUMNS -u CLAUDE_WORKFLOWS_STATUSLINE_PROFILE HOME="$T/home" TMPDIR="$T" PATH="$2$JQ_DIR:/usr/bin:/bin" bash "$(dirname "$INSTALL")/statusline.sh" 2>&1 | sed $'s/\033\\[[0-9;]*m//g'; }
out=$(draw '{"workspace":{"current_dir":"C:\\Users\\me\\new\\food"},"transcript_path":"C:\\Users\\me\\.claude\\projects\\p\\fa.jsonl","model":{"display_name":"Opus"},"context_window":{"used_percentage":12}}' "$T/cyg:")
[ "$out" = "Context 12%  ~/new/food  Opus" ] && ok "the status line reads Windows paths" || bad "the status line garbles Windows paths (got: $out)"
out=$(draw '{"workspace":{"current_dir":"C:\\Users\\me"},"transcript_path":"C:\\Users\\me\\.claude-work\\projects\\p\\fa.jsonl"}' "$T/cyg:")
[ "$out" = "  ~  work" ] && ok "a named profile on Windows shows its name" || bad "a named profile on Windows is wrong (got: $out)"

# A folder beside home keeps its name, and a Windows profile path still gives the profile's name.
out=$(draw '{"workspace":{"current_dir":"C:/Users/megan/app"},"model":{"display_name":"Opus"}}' "$T/cyg:")
case $out in *"~gan"*) bad "a folder beside home is shortened wrongly (got: $out)" ;; *) ok "a folder beside home keeps its name" ;; esac
out=$(printf '%s' '{"workspace":{"current_dir":"C:\\Users\\me"}}' | env -u COLUMNS CLAUDE_CONFIG_DIR='C:\Users\me\.claude-work' HOME="$T/home" TMPDIR="$T" PATH="$T/cyg:$JQ_DIR:/usr/bin:/bin" bash "$(dirname "$INSTALL")/statusline.sh" 2>&1 | sed $'s/\033\\[[0-9;]*m//g')
[ "$out" = "  ~  work" ] && ok "a Windows profile path shows the profile name" || bad "a Windows profile path is shown whole (got: $out)"

# An older install asked for every second, which Windows cannot draw in time: the interval is brought up to date.
settings_of --with statusline --without $NO_PLUGINS
command -v jq >/dev/null && jq '.statusLine.refreshInterval = 1' "$T/home/.claude/settings.json" >"$T/si.json" && mv "$T/si.json" "$T/home/.claude/settings.json"
out=$(real --with statusline)
check "an older refresh interval is updated" "$out" "status line refresh"
[ "$(jq -r '.statusLine.refreshInterval' "$T/home/.claude/settings.json")" = 5 ] && ok "it now refreshes every 5s" || bad "the refresh interval was left at 1"
out=$(real --with statusline)
check "and a run after that says nothing" "$out" "already on"
rm -f "$T/home/.claude"/settings.json.bak.*

# One add-on that cannot be installed must not stop the rest of the run.
cat >"$T/bin/uv" <<'UV'
#!/bin/sh
case "$1 $2" in "tool list") echo "graphifyy v1.0" ;; "tool upgrade") echo "error: failed to build tree-sitter" >&2; exit 1 ;; esac
exit 0
UV
chmod +x "$T/bin/uv"
rm -f "$T/home/.claude/CLAUDE.md" "$T/home/.claude/workflows.local.md"
out=$(real --with graphify 2>&1)
check "a failed add-on says so" "$out" "graphify could not be installed"
check "and the run carries on" "$out" "block written to"
grep -q '^## House rules' "$T/home/.claude/workflows.local.md" && ok "the house rules still land after a failed add-on" || bad "a failed add-on skipped the house rules"
rm -f "$T/bin/uv"

# Without jq there is no status line, and the run says so instead of writing a broken one.
mkdir -p "$T/nojq"; for tool in sh bash sed grep awk date mktemp cp mv rm mkdir rmdir basename dirname cat ls find touch cmp printf stat tr sort uniq head tail wc chmod ln git perl; do
  src=$(PATH=/usr/bin:/bin:/usr/local/bin:/opt/homebrew/bin command -v $tool) && ln -sf "$src" "$T/nojq/$tool"
done
cp "$T/bin/claude" "$T/nojq/claude"
printf '{}\n' >"$T/home/.claude/settings.json"
if PATH=$T/nojq "$T/nojq/bash" -c 'command -v sed >/dev/null && ! command -v jq >/dev/null' 2>/dev/null; then
  out=$(TERM_PROGRAM= SHELL=/bin/zsh ZDOTDIR= HOME=$T/home CLAUDE_CONFIG_DIR=$T/home/.claude XDG_CACHE_HOME=$T/cache PATH=$T/nojq bash "$INSTALL" --with statusline --without $NO_PLUGINS 2>&1)
  check "without jq the status line is left out" "$out" "statusline needs jq"
  check "without jq it is named at the end" "$out" "Not installed: "
  grep -q '"statusLine"' "$T/home/.claude/settings.json" && bad "it wrote a status line without jq" || ok "without jq it writes nothing"
else
  echo "ok   (skipped on this system: a PATH without jq cannot run the stand-in tools)"
fi

# Someone running the installer by hand still learns what they did not get.
rm -rf "$T/home/.claude"; echo '[]' >"$T/plugins.json"
out=$(install)
check "the end names an extra and what it does" "$out" "dev-servers    pills above the prompt"
check "the end shows how to add them" "$out" "--update --with"
check "the end shows how to take things out" "$out" "--remove <names>"
check "the end points at the guided setup" "$out" "set up claude-workflows"
check "--help lists the examples" "$(HOME=$T/home bash "$INSTALL" --help)" "take one back out"

# With a fixed version, `claude plugin update` keeps the old files until someone raises it. Without one, every commit is an update.
for p in workflows byebye paste-preview dev-servers; do
  grep -q '"version"' "$(dirname "$INSTALL")/../plugins/$p/.claude-plugin/plugin.json" && bad "$p: a fixed version blocks updates" || ok "$p: no fixed version, so updates arrive"
done

exit $fail
