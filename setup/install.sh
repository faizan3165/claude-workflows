#!/usr/bin/env bash
# Installs the claude-workflows setup for Claude Code. Safe to re-run (it updates in place).
# Usage: setup/install.sh [--with <names>|all] [--without <names>] [--terminal <names>] [--auto-update on|off] [--update] [--dry-run] [--audit]
#        setup/install.sh --remove <names>|all [--dry-run]
#   Installed unless left out: superpowers mattpocock taste-skill diagram-design impeccable ui-ux-pro-max security-audit graphify
#   Extras, only with --with:  ponytail adhd hallmark marketing byebye paste-preview dev-servers statusline
#   --terminal: which terminal Claude Code runs in (rex, kitty, ghostty, iterm, other), for paste-preview. Default: this one
#   On Windows, paste-preview and dev-servers are left out: they don't work there yet
#   --auto-update: whether Claude Code updates this repo's plugins by itself. Left alone without it
#   --update touches only what is already installed, plus --with. --without never uninstalls. --no-graphify = --without graphify
#   --remove takes any of those names, or `workflows` for this repo's own plugin, and takes it back out: the plugin or
#     skill link, the adhd switch, the Rex lines, the CLAUDE.md block. It runs on its own and keeps your own files
#
# What it touches:
#   - Claude Code plugins (user scope) via `claude plugin marketplace add` / `claude plugin install`
#   - Skill links in $CLAUDE_CONFIG_DIR/skills (default ~/.claude/skills), cloned into ~/.cache/claude-workflows-skills
#   - One marked block in $CLAUDE_CONFIG_DIR/CLAUDE.md (backed up before any change)
#   - $CLAUDE_CONFIG_DIR/.i-have-adhd-always, the plugin's own on switch, only with the adhd extra
#   - $CLAUDE_CONFIG_DIR/workflows.local.md for the user's own additions. Created if missing; the house rules are added once, nothing else in it changes
#   - With paste-preview in Rex: a few marked lines in the shell's startup file (~/.zshenv, or bash's profile), backed up first
#   - graphify CLI via uv or pipx; `graphify install` adds its skill and a short section to ~/.claude/CLAUDE.md (skip with --without graphify)
#   - Installs from before the stable branch: this marketplace's entry in $CLAUDE_CONFIG_DIR/settings.json gets "ref": "stable", backed up first
#   - With --auto-update: the autoUpdate line of this marketplace in $CLAUDE_CONFIG_DIR/settings.json, backed up first
# It never changes permissions, hooks or other settings. --audit then opens Claude Code on the guided setup audit.
set -euo pipefail

CONFIG_DIR=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
CACHE_DIR=${XDG_CACHE_HOME:-$HOME/.cache}/claude-workflows-skills
# Install from the GitHub repo this clone came from, so a fork installs itself.
ORIGIN=$(git -C "$(dirname "${BASH_SOURCE[0]}")" remote get-url origin 2>/dev/null | sed -nE 's#^.*github\.com[:/]([^/]+/[^/]+)$#\1#p' | sed 's/\.git$//' || true)
SOURCE=${CLAUDE_WORKFLOWS_SOURCE:-${ORIGIN:-faizan3165/claude-workflows}}
# stable is main after its tests passed. A fork has no job that moves it, so forks keep their default branch.
[ "$SOURCE" != faizan3165/claude-workflows ] || SOURCE=$SOURCE@stable
BLOCK="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-md-block.md"
RULES="$(dirname "$BLOCK")/house-rules.md"
REX_IMAGES="$(dirname "$BLOCK")/rex-images.sh"
STATUSLINE="$(dirname "$BLOCK")/statusline.sh"
SL_REFRESH=5 # Windows cancels a status line run that takes longer than the interval
CORE="superpowers mattpocock taste-skill diagram-design impeccable ui-ux-pro-max security-audit graphify"
EXTRAS="ponytail adhd hallmark marketing byebye paste-preview dev-servers statusline"
REMOVE=""
PLUGIN_OF="superpowers=superpowers@claude-plugins-official mattpocock=mattpocock-skills@mattpocock taste-skill=taste-skill@taste-skill
diagram-design=diagram-design@diagram-design ponytail=ponytail@ponytail adhd=i-have-adhd@i-have-adhd hallmark=hallmark@hallmark
marketing=marketing-skills@marketingskills byebye=byebye@claude-workflows paste-preview=paste-preview@claude-workflows
dev-servers=dev-servers@claude-workflows workflows=workflows@claude-workflows"
TERMINAL=${TERM_PROGRAM:-} WITH="" WITHOUT="" SKIPPED="" AUTO="" UPDATE=0 DRY_RUN=0 AUDIT=0
export PATH="$HOME/.local/bin:$PATH"
case $(uname -s) in
  Darwin) OS=macOS NOT_HERE="" ;;
  MINGW*|MSYS*|CYGWIN*) OS=Windows NOT_HERE=paste-preview,dev-servers ;;
  *) OS=Linux NOT_HERE="" ;;
esac

while [ $# -gt 0 ]; do
  case $1 in
    --with) WITH=${2?--with needs a comma-separated list}; shift 2 ;;
    --with=*) WITH=${1#*=}; shift ;;
    --without) WITHOUT=$WITHOUT,${2?--without needs a comma-separated list}; shift 2 ;;
    --without=*) WITHOUT=$WITHOUT,${1#*=}; shift ;;
    --terminal) TERMINAL=${2?--terminal needs a comma-separated list}; check_terminal=1; shift 2 ;;
    --terminal=*) TERMINAL=${1#*=}; check_terminal=1; shift ;;
    --auto-update) AUTO=${2?--auto-update needs on or off}; check_auto=1; shift 2 ;;
    --auto-update=*) AUTO=${1#*=}; check_auto=1; shift ;;
    --remove) REMOVE=${2?--remove needs a comma-separated list}; removing=1; shift 2 ;;
    --remove=*) REMOVE=${1#*=}; removing=1; shift ;;
    --no-graphify) WITHOUT=$WITHOUT,graphify; shift ;;
    --update) UPDATE=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --audit) AUDIT=1; shift ;;
    -h|--help)
      sed -n '2,12p' "$0" | sed 's/^# //; s/^#//'
      echo
      echo "Examples:"
      echo "  bash $0                                  the workflows plugin and the core skills"
      echo "  bash $0 --with paste-preview,byebye      add two of the extras"
      echo "  bash $0 --update --with all              update what is there and add the rest"
      echo "  bash $0 --remove marketing               take one back out"
      echo "  bash $0 --with all --dry-run             show every change, do none of them"
      exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

WITH=${WITH//[[:space:]]/} WITHOUT=${WITHOUT//[[:space:]]/} TERMINAL=${TERMINAL//[[:space:]]/} REMOVE=${REMOVE//[[:space:]]/}
REMOVABLE="$CORE $EXTRAS workflows"
if [ -n "${removing:-}" ]; then
  [ -n "$REMOVE" ] || { echo "--remove needs at least one name (choose from: $CORE $EXTRAS workflows all)" >&2; exit 2; }
  [ -z "$WITH$WITHOUT$AUTO" ] && [ "$UPDATE" = 0 ] && [ "$AUDIT" = 0 ] || { echo "--remove runs on its own (only --dry-run goes with it)" >&2; exit 2; }
  for name in ${REMOVE//,/ }; do
    case " $REMOVABLE all " in *" $name "*) ;; *) echo "unknown name: $name (choose from: $REMOVABLE all)" >&2; exit 2 ;; esac
  done
fi
if [ -n "${check_terminal:-}" ]; then
  for name in ${TERMINAL//,/ }; do
    case $name in rex|kitty|ghostty|iterm|other) ;; *) echo "unknown terminal: $name (choose from: rex kitty ghostty iterm other)" >&2; exit 2 ;; esac
  done
fi
if [ -n "${check_auto:-}" ]; then
  case $AUTO in on|off) ;; *) echo "--auto-update needs on or off" >&2; exit 2 ;; esac
fi
for name in ${WITH//,/ } ${WITHOUT//,/ }; do
  case " $CORE $EXTRAS all " in *" $name "*) ;; *) echo "unknown name: $name (choose from: $CORE $EXTRAS all)" >&2; exit 2 ;; esac
done

what_is() { # <name>: one line for the person reading the output
  case $1 in
    superpowers) echo "process skills: brainstorming, plans, TDD, debugging" ;;
    mattpocock) echo "TypeScript and code-review skills" ;;
    taste-skill) echo "design taste for frontend work and copy" ;;
    diagram-design) echo "architecture and flow diagrams" ;;
    impeccable) echo "frontend design, critique and polish" ;;
    ui-ux-pro-max) echo "UI and UX patterns, palettes, fonts" ;;
    security-audit) echo "security review of code and config" ;;
    graphify) echo "answers questions about big repos from a graph" ;;
    ponytail) echo "lazy senior dev: the smallest change that works" ;;
    adhd) echo "short replies, numbered steps, one next action" ;;
    hallmark) echo "website and landing page design" ;;
    marketing) echo "53 marketing skills (ads, SEO, launches)" ;;
    byebye) echo "say bye and the session wraps up and closes" ;;
    paste-preview) echo "shows a pasted image in the terminal" ;;
    dev-servers) echo "pills above the prompt for running servers" ;;
    statusline) echo "context, usage, folder, branch and model, on one line or two" ;;
    workflows) echo "this repo's own plugin: routing and the pre-PR gate" ;;
    *) echo "" ;;
  esac
}

run() { echo "+ $*"; [ "$DRY_RUN" = 1 ] || "$@"; }
has() { command -v "$1" >/dev/null 2>&1; }
listed() { case ",$1," in *",$2,"*|*",all,"*) return 0 ;; *) return 1 ;; esac; } # <list> <name>, all included
named() { case ",$1," in *",$2,"*) return 0 ;; *) return 1 ;; esac; }  # the name itself, not all

pick() { # <name> <command that succeeds if it is already installed>
  local name=$1; shift
  # A name spelled out beats a blanket all, either way round, so --with x --without all installs x.
  if named "$WITHOUT" "$name"; then :
  elif named "$WITH" "$name"; then return 0
  elif listed "$WITHOUT" "$name"; then :
  elif listed "$WITH" "$name"; then return 0
  elif [ "$UPDATE" = 1 ]; then "$@" && return 0
  else case " $CORE " in *" $name "*) return 0 ;; esac; fi
  "$@" || SKIPPED="$SKIPPED,$name"
  return 1
}

# Taking things out clones nothing, so it needs no git.
NEEDS=claude; [ -n "${removing:-}" ] || NEEDS="claude git"
[ "${REMOVE:-}" = statusline ] && NEEDS=""   # that one only edits this profile's settings.json
for tool in $NEEDS; do has "$tool" || { echo "missing required tool: $tool" >&2; exit 1; }; done

startup_file() { # prints the file the Rex lines belong in for this shell, the same one when installing and when removing
  local file
  case ${SHELL##*/} in
    zsh) printf '%s' "${ZDOTDIR:-$HOME}/.zshenv" ;;
    bash)
      for file in "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
        [ -e "$file" ] && { printf '%s' "$file"; return 0; }
      done
      printf '%s' "$HOME/.bash_profile" ;;
    *) return 1 ;;
  esac
}

PLUGINS=$(claude plugin list --json 2>/dev/null) || PLUGINS_FAILED=1
installed() { case $PLUGINS in *"\"id\": \"$1\""*) return 0 ;; *) return 1 ;; esac; }
# Profiles can share one plugins folder, so a plugin can be installed and still off in this one.
switched_off() { printf '%s\n' "$PLUGINS" | awk -v id="\"id\": \"$1\"" '/"id": /{mine=index($0,id)} mine && /"enabled": false/{off=1} END{exit !off}'; }


# Only what points into this setup's own clones comes out. A folder of their own, or a link anywhere else, is left alone.
ours() { # <path>
  local target
  target=$(cd -P "$1" 2>/dev/null && pwd -P) || return 1
  case $target/ in "$(cd -P "$CACHE_DIR" 2>/dev/null && pwd -P || printf '%s' "$CACHE_DIR")"/*) return 0 ;; *) return 1 ;; esac
}

drop_link() { # <skill name>
  local dest=$CONFIG_DIR/skills/$1
  if [ ! -e "$dest" ] && [ ! -L "$dest" ]; then echo "= $1 is not there"; return 0; fi
  if ! ours "$dest"; then
    echo "! $dest was not put there by this setup; left untouched"
    return 0
  fi
  if [ -L "$dest" ]; then run rm "$dest"; return 0; fi
  if [ "$OS" = Windows ] && [ -d "$dest" ]; then # a junction: rmdir takes it out without touching what it points at
    if [ "$DRY_RUN" = 1 ]; then echo "+ rm $dest"; return 0; fi
    cmd //c rmdir "$(cygpath -w "$dest")" >/dev/null 2>&1 && return 0
  fi
  echo "! $dest is not a link this setup made; left untouched"
}

drop_block() { # <file> <first line of the block> <last line>: cuts it out, keeping a backup
  local file=$1 start=$2 end=$3 tmp backup
  [ -e "$file" ] && grep -qF "$start" "$file" || { echo "= nothing to take out of $file"; return 0; }
  # Without its end line the block has no end, and cutting to the end of the file would take their own lines with it.
  if ! grep -qF "$end" "$file"; then
    echo "! $file has the first claude-workflows line but not the last; left untouched. Take those lines out by hand."
    return 0
  fi
  if [ "$DRY_RUN" = 1 ]; then echo "+ take the claude-workflows lines out of $file"; return 0; fi
  tmp=$file.new.$$
  awk -v s="$start" -v e="$end" 'index($0,s){skip=1} !skip{print} index($0,e){skip=0}' "$file" >"$tmp" || { rm -f "$tmp"; echo "! could not read $file; left untouched"; return 1; }
  backup=$file.bak.$(date +%Y%m%d%H%M%S)
  cp "$file" "$backup" || { rm -f "$tmp"; echo "! could not back up $file; left untouched"; return 1; }
  mv "$tmp" "$file" || { rm -f "$tmp"; echo "! could not write $file; the copy before it is at $backup"; return 1; }
  echo "+ took the claude-workflows lines out of $file (the copy before it is at $backup)"
}

rex_file() { # prints the startup file that holds the Rex lines, wherever a past run put them
  local file
  for file in "${ZDOTDIR:-$HOME}/.zshenv" "$HOME/.bash_profile" "$HOME/.bash_login" "$HOME/.profile"; do
    if grep -qs CLAUDE_CODE_FORCE_TERMINAL_IMAGES "$file"; then printf '%s' "$file"; return 0; fi
  done
  return 1
}

settings_file() { # the real file, so a settings.json kept as a symlink stays a symlink
  local f=$CONFIG_DIR/settings.json
  while [ -L "$f" ]; do
    local to; to=$(readlink "$f") || break
    case $to in /*) f=$to ;; *) f=$(dirname "$f")/$to ;; esac
  done
  printf '%s' "$f"
}

edit_settings() { # $1 a jq program, $2 what to call the result; keeps the file's permissions and backs it up
  local settings tmp mode backup
  settings=$(settings_file); tmp=$settings.new.$$
  jq "$1" "$settings" >"$tmp" 2>/dev/null && [ -s "$tmp" ] || { rm -f "$tmp"; echo "! could not read $settings; left untouched" >&2; return 1; }
  mode=$(stat -f %Lp "$settings" 2>/dev/null || stat -c %a "$settings" 2>/dev/null) && [ -n "$mode" ] && chmod "$mode" "$tmp" 2>/dev/null
  backup=$settings.bak.$(date +%Y%m%d%H%M%S).$$
  cp -p "$settings" "$backup" || { rm -f "$tmp"; echo "! could not back up $settings; left untouched" >&2; return 1; }
  mv "$tmp" "$settings" || { rm -f "$tmp"; echo "! could not write $settings" >&2; return 1; }
  echo "+ $2 ($settings; the copy before it is at $backup)"
}

statusline_now() { # the status-line command this profile runs, if any
  local settings; settings=$(settings_file)
  [ -e "$settings" ] || return 1
  if has jq; then jq -r '.statusLine.command // empty' "$settings" 2>/dev/null; else grep -o '"command"[^,}]*' "$settings" 2>/dev/null | head -1; fi
}

from_a_clone() { # true for this setup's status line in any clone, so a clone that moved is still ours
  case ${1:-} in *setup/statusline.sh*) return 0 ;; *) return 1 ;; esac
}

drop_statusline() { # only ours comes out; a status line of their own is left alone
  local now; now=$(statusline_now) || true
  if [ -z "${now:-}" ]; then echo "= no status line to take out"; return 0; fi
  from_a_clone "$now" || { echo "! the status line in $(settings_file) is not the one from this setup; left untouched"; return 0; }
  if ! has jq; then echo "! taking the status line out needs jq; take statusLine out of $(settings_file) by hand" >&2; return 1; fi
  if [ "$DRY_RUN" = 1 ]; then echo "+ take the status line out of $(settings_file)"; return 0; fi
  edit_settings 'del(.statusLine)' "status line taken out"
}

if [ -n "${removing:-}" ]; then
  echo "== Removing"
  if listed "$REMOVE" statusline; then drop_statusline || failed=1; fi
  if [ -n "${PLUGINS_FAILED:-}" ] && [ "$REMOVE" = statusline ]; then
    [ -n "${failed:-}" ] && exit 1
    exit 0
  fi
  if [ -n "${PLUGINS_FAILED:-}" ]; then
    echo "! Could not ask Claude Code what is installed, so nothing was uninstalled. Check that \`claude plugin list\` works, then run this again." >&2
    exit 1
  fi
  for name in $REMOVABLE; do
    listed "$REMOVE" "$name" || continue
    [ "$name" = statusline ] && continue
    id=""
    for pair in $PLUGIN_OF; do case $pair in "$name="*) id=${pair#*=} ;; esac; done
    if [ -n "$id" ]; then
      if installed "$id"; then run claude plugin uninstall "$id" --scope user; else echo "= $name is not installed"; fi
    else
      drop_link "$name"
    fi
    case $name in
      adhd) if [ -e "$CONFIG_DIR/.i-have-adhd-always" ]; then run rm "$CONFIG_DIR/.i-have-adhd-always" || { echo "! could not switch adhd off: $CONFIG_DIR/.i-have-adhd-always is still there" >&2; failed=1; }; fi ;;
      paste-preview)
        if file=$(rex_file); then drop_block "$file" 'claude-workflows: lets Claude Code draw images in Rex' 'claude-workflows: end' || failed=1
        else echo "= no Rex lines in any startup file"; fi ;;
      graphify) if has graphify; then echo "! The graphify command itself is still installed and may be shared with other profiles. To take it out too: uv tool uninstall graphifyy (or pipx uninstall graphifyy). Its own section in $CONFIG_DIR/CLAUDE.md stays as well."; fi ;;
      workflows) drop_block "$CONFIG_DIR/CLAUDE.md" '<!-- claude-workflows:start' '<!-- claude-workflows:end -->' || failed=1 ;;
    esac
  done
  if [ -n "${failed:-}" ]; then
    echo "! Some of it could not be taken out; the lines above say which. Nothing else was changed." >&2
    exit 1
  fi
  echo "== Done. Restart Claude Code. Your own files stay as they are: $CONFIG_DIR/workflows.local.md, and anything outside the block in $CONFIG_DIR/CLAUDE.md."
  exit 0
fi

link() { # <target> <link>
  if [ "$OS" != Windows ]; then ln -sfn "$1" "$2"; return; fi
  # Git Bash's ln copies the folder, and a copy never updates. A junction is a real link and needs no admin rights.
  [ ! "$2" -ef "$1" ] || return 0
  [ ! -L "$2" ] || rm "$2"
  cmd //c mklink //J "$(cygpath -w "$2")" "$(cygpath -w "$1")" >/dev/null
}

marketplace() { # <name> <source>
  if claude plugin marketplace list --json 2>/dev/null | grep -qF "\"name\": \"$1\""; then
    echo "= marketplace $1"
    run claude plugin marketplace update "$1" >/dev/null
  else
    run claude plugin marketplace add "$2"
  fi
}

plugin() { # <plugin@marketplace> [name in --with]
  if installed "$1"; then
    echo "= plugin $1"
    run claude plugin update "$1" --scope user >/dev/null
    if { [ "$UPDATE" = 0 ] || listed "$WITH" "${2:-workflows}"; } && switched_off "$1"; then run claude plugin enable "$1" --scope user; fi
  else
    run claude plugin install "$1" --scope user
  fi
}

left_out() { # <name> <why>: says it plainly and keeps going
  echo "! $1 could not be installed: $2. The rest of the setup carries on."
  SKIPPED="$SKIPPED,$1"
}

pick_plugin() { # <name> <github owner/repo> <plugin@marketplace>
  if pick "$1" installed "$3"; then
    marketplace "${3#*@}" "$2" || { left_out "$1" "its marketplace could not be added"; return 0; }
    plugin "$3" "$1" || left_out "$1" "Claude Code refused it (the error above says why)"
  fi
}

has_skill() { [ -e "$CONFIG_DIR/skills/$1" ] || [ -L "$CONFIG_DIR/skills/$1" ]; }

skill_link() { # <skill-name> <github owner/repo> <path to skill folder in repo>
  local src="$CACHE_DIR/src/${2//\//__}" dest="$CONFIG_DIR/skills/$1"
  pick "$1" has_skill "$1" || return 0
  if [ -d "$src/.git" ]; then run git -C "$src" pull --ff-only --quiet || echo "! could not update $2; keeping the current copy"
  else run git clone --depth 1 --quiet "https://github.com/$2.git" "$src"; fi
  if [ -e "$dest" ] && [ ! -L "$dest" ]; then
    echo "! $dest already exists and is not a link; left untouched"
    return
  fi
  run mkdir -p "$CONFIG_DIR/skills"
  run link "$src/$3" "$dest"
}

# Claude Code refuses to add a branch on top of an entry without one, and removing the entry uninstalls its plugins.
follow_stable() {
  local settings=$CONFIG_DIR/settings.json tmp backup
  case $SOURCE in *@stable) ;; *) return 0 ;; esac
  tmp=$(mktemp)
  if ! perl -0777 -pe 's/("claude-workflows"\s*:\s*\{[^{}]*"source"\s*:\s*\{[^{}]*"repo"\s*:\s*"faizan3165\/claude-workflows")(\s*\})/$1, "ref": "stable"$2/ or exit 1' "$settings" >"$tmp" 2>/dev/null || [ ! -s "$tmp" ]; then rm -f "$tmp"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then echo "+ get updates from the tested stable branch instead of main"; rm -f "$tmp"; return 0; fi
  backup=$settings.bak.$(date +%Y%m%d%H%M%S)
  cp "$settings" "$backup"
  cat "$tmp" >"$settings"
  if claude plugin marketplace add "$SOURCE" >/dev/null; then echo "+ updates now come from the tested stable branch instead of main"
  else cat "$backup" >"$settings"; echo "! Could not switch to the stable branch. Updates still come from main; run this again later."; fi
  rm -f "$tmp"
}

echo "== Plugins"
follow_stable
marketplace claude-workflows "$SOURCE"
plugin workflows@claude-workflows
pick_plugin superpowers anthropics/claude-plugins-official superpowers@claude-plugins-official
pick_plugin mattpocock mattpocock/skills mattpocock-skills@mattpocock
pick_plugin taste-skill Leonxlnx/taste-skill taste-skill@taste-skill
pick_plugin diagram-design cathrynlavery/diagram-design diagram-design@diagram-design
pick_plugin ponytail DietrichGebert/ponytail ponytail@ponytail
pick_plugin adhd ayghri/i-have-adhd i-have-adhd@i-have-adhd
pick_plugin hallmark nutlope/hallmark hallmark@hallmark
pick_plugin marketing coreyhaines31/marketingskills marketing-skills@marketingskills
rex_images() { # the other terminals need nothing
  local file
  listed "$TERMINAL" rex || return 0
  file=$(startup_file) || { echo "! paste-preview needs the lines in $REX_IMAGES in the startup file of ${SHELL:-an unknown shell}. Add them there in that shell's syntax, or ask Claude to."; return 0; }
  if grep -qs CLAUDE_CODE_FORCE_TERMINAL_IMAGES "$file"; then echo "= $file already lets Claude Code draw images in Rex"; return 0; fi
  if [ "$DRY_RUN" = 1 ]; then echo "+ let Claude Code draw images in Rex: add a few lines to $file"; return 0; fi
  if [ -s "$file" ]; then cp "$file" "$file.bak.$(date +%Y%m%d%H%M%S)"; fi
  { echo; cat "$REX_IMAGES"; } >> "$file"
  echo "! Added a few lines to $file so Claude Code can draw images in Rex. Start it in a new Rex tab; old tabs don't have them."
}

# Claude Code refuses a mod when it is older than the mod needs; the rest still installs.
for mod in byebye paste-preview dev-servers; do
  if listed "$NOT_HERE" "$mod"; then
    if ! listed "$WITHOUT" "$mod"; then
      [ "$UPDATE" = 1 ] && ! listed "$WITH" "$mod" || SKIPPED="$SKIPPED,$mod"
      listed "$WITH" "$mod" && echo "! $mod doesn't work on $OS yet, so it was left out."
    fi
    continue
  fi
  pick "$mod" installed "$mod@claude-workflows" || continue
  if ! plugin "$mod@claude-workflows" "$mod"; then SKIPPED="$SKIPPED,$mod"
  elif [ "$mod" = paste-preview ]; then
    rex_images
    [ -z "${TMUX:-}" ] || echo "! In tmux the preview needs tmux 3.3 or newer and two lines in ~/.tmux.conf: set -g allow-passthrough on, set -g focus-events on. In iTerm2 it stays off inside tmux."
  fi
done
sl_command() { # the command Claude Code runs, with the path quoted so no part of it is taken as shell syntax
  printf "bash '%s'" "$(printf '%s' "$STATUSLINE" | sed "s/'/'\\\\''/g")"
}

has_statusline() { # true when this profile already runs this setup's status line, from this clone
  local now; now=$(statusline_now) || return 1
  case ${now:-} in *"$STATUSLINE"*) return 0 ;; *) return 1 ;; esac
}

statusline_interval() { jq -r '.statusLine.refreshInterval // empty' "$(settings_file)" 2>/dev/null; }
set_statusline() {
  local settings now
  settings=$(settings_file)
  if ! has jq; then echo "! statusline needs jq (brew install jq, apt install jq, or winget install jqlang.jq); left out"; SKIPPED="$SKIPPED,statusline"; return 0; fi
  if has_statusline; then
    # An older install still asks for every second, which is faster than Windows can draw it, so each run is cancelled.
    if [ "$(statusline_interval)" = "$SL_REFRESH" ]; then echo "= status line already on, and it follows this clone"; return 0; fi
    if [ "$DRY_RUN" = 1 ]; then echo "+ slow the status line to every ${SL_REFRESH}s (writes refreshInterval in $settings)"; return 0; fi
    edit_settings ".statusLine.refreshInterval = $SL_REFRESH" "status line refresh" || SKIPPED="$SKIPPED,statusline"
    return 0
  fi
  now=$(statusline_now) || true
  if [ -n "${now:-}" ] && ! from_a_clone "$now"; then
    echo "! this profile already shows a status line of its own: $now"
    echo "  it is kept. To use this one instead, take that line out of $settings (a copy is made first) and run this again with --with statusline"
    SKIPPED="$SKIPPED,statusline"; return 0
  fi
  [ -z "${now:-}" ] || echo "= the status line points at another copy of this repo; pointing it at this one"
  if [ "$DRY_RUN" = 1 ]; then echo "+ show the claude-workflows status line (writes statusLine in $settings)"; return 0; fi
  mkdir -p "$CONFIG_DIR"; [ -e "$settings" ] || { echo '{}' >"$settings"; chmod 600 "$settings" 2>/dev/null; }
  if ! edit_settings "$(printf '.statusLine = {type: "command", command: %s, refreshInterval: '"$SL_REFRESH"'}' "$(printf '%s' "$(sl_command)" | jq -R .)")" "status line on"; then
    SKIPPED="$SKIPPED,statusline"; return 0
  fi
  echo "  It reads $STATUSLINE, so updates arrive with the repo. For plain words instead of icons, set CLAUDE_WORKFLOWS_STATUSLINE_ICONS=0"
}

if pick statusline has_statusline; then echo "== Status line"; set_statusline; fi

# The adhd plugin stays off until this file exists.
if listed "$WITH" adhd && ! listed "$WITHOUT" adhd; then run touch "$CONFIG_DIR/.i-have-adhd-always"; fi

auto_update() { # [true|false] prints settings.json with the switch set, or its current value. Fails if this marketplace isn't declared there
  VALUE=${1:-} perl -0777 -ne '
    s/("claude-workflows"\s*:\s*)(\{(?:[^{}]|\{[^{}]*\})*\})/$1\0/ or exit 1;
    my $entry = $2;
    unless ($ENV{VALUE}) { print $entry =~ m{"autoUpdate"\s*:\s*(true|false)} ? $1 : "unset"; exit }
    $entry =~ s/("autoUpdate"\s*:\s*)(?:true|false)/$1$ENV{VALUE}/ or $entry =~ s/^\{(\s*)/{$1"autoUpdate": $ENV{VALUE},$1/;
    s/\0/$entry/; print' "$CONFIG_DIR/settings.json" 2>/dev/null
}

echo "== Automatic updates"
by_hand='In Claude Code: /plugin, Marketplaces, claude-workflows'
if [ -z "$AUTO" ]; then
  case $(auto_update || true) in
    true) echo "= on" ;;
    false) echo "= off, their choice" ;;
    *) echo "! They were never asked about automatic updates. Ask them, then run this again with --auto-update on or off." ;;
  esac
elif [ "$DRY_RUN" = 1 ]; then echo "+ turn automatic updates $AUTO for claude-workflows"
else
  [ "$AUTO" = on ] && value=true || value=false
  settings=$CONFIG_DIR/settings.json tmp=$(mktemp)
  if ! auto_update "$value" >"$tmp" || [ ! -s "$tmp" ]; then echo "! Could not turn automatic updates $AUTO. $by_hand"
  elif cmp -s "$tmp" "$settings"; then echo "= already $AUTO"
  else
    cp "$settings" "$settings.bak.$(date +%Y%m%d%H%M%S)"
    cat "$tmp" >"$settings"
    echo "+ automatic updates are $AUTO for claude-workflows"
  fi
  rm -f "$tmp"
fi

echo "== Skills (linked from upstream clones, no hooks)"
skill_link impeccable pbakaus/impeccable plugin/skills/impeccable
skill_link ui-ux-pro-max nextlevelbuilder/ui-ux-pro-max-skill .claude/skills/ui-ux-pro-max
skill_link security-audit cloudflare/security-audit-skill skills/security-audit

if pick graphify has_skill graphify; then
  echo "== graphify"
  ok=1
  if has uv && uv tool list 2>/dev/null | grep -q '^graphifyy '; then run uv tool upgrade graphifyy || ok=""
  elif has pipx && pipx list --short 2>/dev/null | grep -q '^graphifyy '; then run pipx upgrade graphifyy || ok=""
  elif has graphify; then echo "= graphify found (not managed by uv or pipx); left as is"
  elif has uv; then run uv tool install graphifyy || ok=""
  elif has pipx; then run pipx install graphifyy || ok=""
  else echo "! graphify skipped: install uv (https://docs.astral.sh/uv/) or pipx, then re-run"; ok="" no_installer=1; fi
  # A build that fails (no C++ tools, a Python version with no ready-made parts) must not stop the run.
  [ -n "$ok" ] || [ -n "${no_installer:-}" ] || left_out graphify "the error above says why. Another Python version often fixes it: uv tool install --python 3.14 graphifyy"
  if [ -n "$ok" ] && has graphify; then
    run graphify install --platform claude || left_out graphify "its own install step failed"
    if [ "$CONFIG_DIR" != "$HOME/.claude" ] && [ ! -e "$CONFIG_DIR/skills/graphify" ]; then
      run link "$HOME/.claude/skills/graphify" "$CONFIG_DIR/skills/graphify" || true
    fi
  fi
fi

echo "== CLAUDE.md block"
claude_md="$CONFIG_DIR/CLAUDE.md"
if [ "$DRY_RUN" = 1 ]; then
  echo "+ write the claude-workflows block into $claude_md"
else
  mkdir -p "$CONFIG_DIR"
  touch "$claude_md"
  tmp=$(mktemp)
  awk -v block="$BLOCK" '
    function emit(  line) { while ((getline line < block) > 0) print line; close(block) }
    /<!-- claude-workflows:start/ { emit(); skip = 1; found = 1; next }
    /<!-- claude-workflows:end -->/ { skip = 0; next }
    !skip { print }
    END { if (!found) { if (NR > 0) print ""; emit() } }
  ' "$claude_md" > "$tmp"
  if cmp -s "$tmp" "$claude_md"; then
    echo "= block up to date"
  else
    [ -s "$claude_md" ] && cp "$claude_md" "$claude_md.bak.$(date +%Y%m%d%H%M%S)"
    cat "$tmp" > "$claude_md"
    echo "+ block written to $claude_md"
  fi
  rm -f "$tmp"
fi

local_md="$CONFIG_DIR/workflows.local.md"
if [ -e "$local_md" ]; then
  echo "= $local_md kept"
elif [ "$DRY_RUN" = 1 ]; then
  echo "+ create $local_md"
else
  printf '# Local workflow additions\n\nYour own additions to the claude-workflows skills. Updates never touch this file.\n\n## Routing\n\n## Pre-PR gate\n\n## Design\n\n## Conventions\n' > "$local_md"
  echo "+ created $local_md"
fi
if grep -q '^## House rules' "$local_md" 2>/dev/null; then
  echo "= house rules kept as they are"
elif [ "$DRY_RUN" = 1 ]; then
  echo "+ add the house rules to $local_md:"; grep '^- ' "$RULES"
else
  { echo; cat "$RULES"; } >> "$local_md"
  echo "! Three house rules are on. Change or delete any of them in $local_md; updates never touch that section:"; grep '^- ' "$RULES"
fi

echo "== Done. Restart Claude Code, then just ask in plain words (\"fix …\", \"is this ready for a PR?\", \"polish this screen\")."
if [ -n "$SKIPPED" ]; then
  echo
  echo "Not installed: ${SKIPPED#,}. Each one, and what it does:"
  for name in ${SKIPPED//,/ }; do printf '  %-14s %s\n' "$name" "$(what_is "$name")"; done
  echo "  Add any of them:    bash $0 --update --with ${SKIPPED#,}"
fi
echo "  Take any back out:  bash $0 --remove <names>"
echo "  Walk through it with Claude instead: open Claude Code here and say \"set up claude-workflows\"."


if [ "$AUDIT" = 1 ]; then
  echo "+ claude /workflows:audit-setup"
  [ "$DRY_RUN" = 1 ] || exec claude "/workflows:audit-setup"
fi
