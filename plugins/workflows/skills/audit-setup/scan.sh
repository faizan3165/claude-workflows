#!/usr/bin/env bash
# Read-only inventory of a Claude Code setup, for the audit-setup skill.
# Usage: scan.sh [--repo <dir>] [--clone <dir>]    full scan
#        scan.sh show <file>                       print a file with secret values masked
#
# Output: "== SECTION" headers, then one fact or finding per line, sorted. $HOME prints as ~,
# the --repo folder as <repo>. Secret values are never printed. Line codes:
#   PROFILES   PROFILE <dir> active|inactive · ALIAS <rcfile>:<line> <name> -> <dir>
#   CLAUDE_MD  CLAUDE_MD <file> <lines> · IMPORT <file>:<line> -> <target> ok
#              BROKEN_IMPORT <file>:<line> -> <target> · LARGE_CLAUDE_MD <file> <lines>
#   RULES      RULE claude|cursor|agents|contributing <file> · SAME_RULE_NAME <name> <files…>
#   SKILLS     SKILL <profile> <name> link|dir · BROKEN_SKILL_LINK <path> -> <target>
#              DUPLICATE_SKILL <name> <paths…> · SAME_AS_WORKFLOWS_SKILL <path> workflows:<name>
#   DRIFT      DRIFT rule|skill|hook <name> present=<profiles> missing=<profiles>
#   PLUGINS    PLUGIN <profile> <id> enabled|disabled · DUPLICATE_PLUGIN <profile> <name> <ids>
#              BAD_JSON <file>
#   HOOKS      HOOK <settings file> <event> <command> · DEAD_HOOK <settings file> <event> <missing path>
#   MCP        MCP <file> <server name>
#   ROUTING    ROUTER|ROUTE_HOOK|MANAGED_BLOCK|LOCAL_IMPORT <profile> <status>; status is ok, missing,
#              disabled, duplicated, outdated (enabled plugin version ships no hook) or
#              NOT_INSTALLED_YET (running from a clone, plugin not enabled)
#   SECRETS    SECRET <file>:<line> <kind> tracked|untracked (tracked = committed in a git repo, symlinks followed)
#   SUMMARY    COUNT <CODE> <n> per finding code, COUNT ROUTING <n>, COUNT MUTED <n>
#   Without jq, each JSON-based section prints NEEDS_JQ <SECTION> (ROUTING keeps MANAGED_BLOCK and LOCAL_IMPORT).
#   A line "<CODE> <subject>  # reason, date" in any profile's workflows.audit-decisions turns the
#   finding "<CODE> <subject>", "<CODE> <subject> <status>" or "<CODE> <subject> present=…" into
#   "MUTED <CODE> <subject>". SECRET findings are never muted.
set -u
export LC_ALL=C

# A name holding a secret: one of these words, any case, ending the name or followed by _ . or -
# (so outputTokens and compass are not secrets).
NAME='[A-Za-z0-9_.-]*([Pp][Aa][Ss][Ss]([Ww][Oo][Rr][Dd]|[Ww][Dd])?|[Pp][Ww][Dd]|[Ss][Ee][Cc][Rr][Ee][Tt]|[Tt][Oo][Kk][Ee][Nn]|[Aa][Pp][Ii][_-]?[Kk][Ee][Yy]|[Aa][Cc][Cc][Ee][Ss][Ss][_-]?[Kk][Ee][Yy]|[Pp][Rr][Ii][Vv][Aa][Tt][Ee][_-]?[Kk][Ee][Yy]|[Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]|[Cc][Rr][Ee][Dd][Ee][Nn][Tt][Ii][Aa][Ll][Ss]?|[_-][Kk][Ee][Yy])([_.-][A-Za-z0-9_.-]*)?'
SEP="[\"']?[[:space:]]*[:=][[:space:]]*"
# Values starting with these are references or paths, not secrets: ${VAR}, $VAR, <placeholder>, [REDACTED…], /path, ~/path.
NOT_START='$<[/~'
DQ="\"[^\"$NOT_START][^\"]{5,}\""
SQ="'[^'$NOT_START][^']{5,}'"
BARE="[^[:space:]\"'${NOT_START}0-9{(][^]},[:space:]]{5,}"
SECRET_KINDS="anthropic_or_openai stripe github aws google slack private_key bearer_token url_credentials assignment"
re_anthropic_or_openai='(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}'
re_stripe='[sr]k_(live|test)_[A-Za-z0-9]{10,}'
re_github='gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}'
re_aws='AKIA[0-9A-Z]{16}'
re_google='AIza[0-9A-Za-z_-]{30,}'
re_slack='xox[abpr]-[A-Za-z0-9-]{10,}'
re_private_key='-----BEGIN [A-Z ]*PRIVATE KEY-----'
re_bearer_token='[Bb]earer[[:space:]]+[A-Za-z0-9._~+/=-]{8,}'
re_url_credentials="://[^/[:space:]:@\"']+:[^/[:space:]@\"']+@"
re_assignment="$NAME$SEP($DQ|$SQ|$BARE)"

mask() {
  sed -E \
    -e "s#-----BEGIN [A-Z ]*PRIVATE KEY-----.*-----END [A-Z ]*PRIVATE KEY-----#[REDACTED:private_key]#g" \
    -e "/-----BEGIN [A-Z ]*PRIVATE KEY-----/,/-----END [A-Z ]*PRIVATE KEY-----/{" \
    -e "/-----BEGIN [A-Z ]*PRIVATE KEY-----/!d" \
    -e "s#-----BEGIN [A-Z ]*PRIVATE KEY-----.*#[REDACTED:private_key]#" \
    -e "}" \
    -e "s#($NAME$SEP\")[^\"$NOT_START][^\"]{5,}\"#\\1[REDACTED:assignment]\"#g" \
    -e "s#($NAME$SEP')[^'$NOT_START][^']{5,}'#\\1[REDACTED:assignment]'#g" \
    -e "s#($NAME$SEP)$BARE.*#\\1[REDACTED:assignment]#" \
    -e "s#([Bb]earer[[:space:]]+)[A-Za-z0-9._~+/=-]{8,}#\\1[REDACTED:bearer_token]#g" \
    -e "s#(://[^/[:space:]:@\"']+:)[^/[:space:]@\"']+@#\\1[REDACTED:url_credentials]@#g" \
    -e "s#(^|[^A-Za-z0-9])sk-[A-Za-z0-9_-]{20,}#\\1[REDACTED:anthropic_or_openai]#g" \
    -e "s#[sr]k_(live|test)_[A-Za-z0-9]{10,}#[REDACTED:stripe]#g" \
    -e "s#gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}#[REDACTED:github]#g" \
    -e "s#AKIA[0-9A-Z]{16}#[REDACTED:aws]#g" \
    -e "s#AIza[0-9A-Za-z_-]{30,}#[REDACTED:google]#g" \
    -e "s#xox[abpr]-[A-Za-z0-9-]{10,}#[REDACTED:slack]#g"
}

if [ "${1:-}" = show ]; then
  [ -f "${2:-}" ] || { echo "no such file: ${2:-}" >&2; exit 2; }
  mask <"$2"
  exit 0
fi

SELF_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
WORKFLOWS_SKILLS=$(dirname "$SELF_DIR")
REPO="" CLONE=""
case $WORKFLOWS_SKILLS in */plugins/workflows/skills) CLONE=${WORKFLOWS_SKILLS%/plugins/workflows/skills} ;; esac

while [ $# -gt 0 ]; do
  case $1 in
    --repo|--clone)
      [ $# -ge 2 ] || { echo "$1 needs a folder" >&2; exit 2; }
      dir=$(cd "$2" 2>/dev/null && pwd) || { echo "no such folder: $2" >&2; exit 2; }
      [ "$1" = --repo ] && REPO=$dir || CLONE=$dir
      shift 2 ;;
    -h|--help) sed -n '2,4p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done
HOME=${HOME%/}

SECTIONS="PROFILES CLAUDE_MD RULES SKILLS DRIFT PLUGINS HOOKS MCP ROUTING SECRETS"
for s in $SECTIONS; do eval "out_$s="; done
emit() { local v="out_$1"; printf -v "$v" '%s%s\n' "${!v}" "$2"; }

disp() {
  if [ -n "$REPO" ]; then
    case $1 in "$REPO"/*) printf '<repo>/%s' "${1#"$REPO"/}"; return ;; esac
  fi
  case $1 in
    "$HOME"/*) printf '~/%s' "${1#"$HOME"/}" ;;
    *) printf '%s' "$1" ;;
  esac
}

expand_path() { # <path as written> <dir it is relative to>
  case $1 in
    '~/'*) printf '%s/%s' "$HOME" "${1#'~/'}" ;;
    '$HOME/'*) printf '%s/%s' "$HOME" "${1#'$HOME/'}" ;;
    '${HOME}/'*) printf '%s/%s' "$HOME" "${1#'${HOME}/'}" ;;
    /*) printf '%s' "$1" ;;
    *) printf '%s/%s' "$2" "$1" ;;
  esac
}

# --- profiles ---
PROFILES=""
add_profile() { case $'\n'"$PROFILES" in *$'\n'"$1"$'\n'*) ;; *) PROFILES="$PROFILES$1"$'\n' ;; esac; }
ACTIVE=${CLAUDE_CONFIG_DIR:-$HOME/.claude}
ACTIVE=${ACTIVE%/}
[ -d "$ACTIVE" ] && add_profile "$ACTIVE"
for d in "$HOME"/.claude*; do
  [ -d "$d" ] && { [ -f "$d/settings.json" ] || [ -f "$d/CLAUDE.md" ]; } && add_profile "$d"
done
PROFILES=$(printf '%s' "$PROFILES" | sort -u)
ALL_PROFILES=$(while IFS= read -r p; do disp "$p"; echo; done <<<"$PROFILES" | sort | paste -sd, -)

while IFS= read -r p; do
  [ -n "$p" ] || continue
  [ "$p" = "$ACTIVE" ] && state=active || state=inactive
  emit PROFILES "PROFILE $(disp "$p") $state"
done <<<"$PROFILES"

for rc in .zshrc .bashrc .bash_profile .zprofile .profile; do
  [ -f "$HOME/$rc" ] || continue
  while IFS=: read -r n text; do
    name=env
    case $text in
      *alias\ *=*) name=$(printf '%s' "$text" | sed -E 's/.*alias[[:space:]]+([^=[:space:]]+)=.*/\1/') ;;
      *export\ *) name=export ;;
      *'()'*) name=$(printf '%s' "$text" | sed -E 's/^[[:space:]]*(function[[:space:]]+)?([^([:space:]]+).*/\2/') ;;
    esac
    dir=$(printf '%s' "$text" | sed -nE "s/.*CLAUDE_CONFIG_DIR=(\"([^\"]*)\"|'([^']*)'|([^\"' ;]+)).*/\\2\\3\\4/p")
    [ -n "$dir" ] && dir=$(disp "$(expand_path "$dir" "$HOME")") || dir="?"
    emit PROFILES "ALIAS ~/$rc:$n $name -> $dir"
  done < <(grep -n 'CLAUDE_CONFIG_DIR=' "$HOME/$rc")
done

# --- CLAUDE.md files and their imports ---
imports_of() { # <file>: "<line>:@<path>" for each import, skipping fenced code blocks like Claude Code does
  awk '/^[ \t]*(```|~~~)/ { fence = !fence; next } !fence && /^@[^ \t]/ { print NR ":" $1 }' "$1"
}
import_target() { # <@path> <importing file>: collapses ./ and ../ so a visited check sees one path per file
  local target dir
  target=$(expand_path "${1#@}" "$(dirname "$2")")
  dir=$(cd "$(dirname "$target")" 2>/dev/null && pwd) && target=$dir/${target##*/}
  printf '%s' "$target"
}
CONFIG_FILES=""
queue=""
while IFS= read -r p; do [ -f "$p/CLAUDE.md" ] && queue="$queue$p/CLAUDE.md"$'\n'; done <<<"$PROFILES"
if [ -n "$REPO" ]; then
  for f in "$REPO/CLAUDE.md" "$REPO/.claude/CLAUDE.md"; do [ -f "$f" ] && queue="$queue$f"$'\n'; done
fi
ROOT_MDS=$queue
visited=$'\n'
while [ -n "$queue" ]; do
  f=${queue%%$'\n'*}
  queue=${queue#*$'\n'}
  case $visited in *$'\n'"$f"$'\n'*) continue ;; esac
  visited="$visited$f"$'\n'
  CONFIG_FILES="$CONFIG_FILES$f"$'\n'
  case $'\n'"$ROOT_MDS" in
    *$'\n'"$f"$'\n'*)
      lines=$(wc -l <"$f" | tr -d ' ')
      emit CLAUDE_MD "CLAUDE_MD $(disp "$f") $lines"
      [ "$lines" -gt 400 ] && emit CLAUDE_MD "LARGE_CLAUDE_MD $(disp "$f") $lines" ;;
  esac
  while IFS=: read -r n ref; do
    [ -n "$ref" ] || continue
    target=$(import_target "$ref" "$f")
    if [ -e "$target" ]; then
      emit CLAUDE_MD "IMPORT $(disp "$f"):$n -> $(disp "$target") ok"
      [ -f "$target" ] && queue="$queue$target"$'\n'
    else
      emit CLAUDE_MD "BROKEN_IMPORT $(disp "$f"):$n -> $(disp "$target")"
    fi
  done < <(imports_of "$f")
done

# --- rules ---
rule_list="" # name<TAB>display path
add_rule() { # <kind> <file>
  emit RULES "RULE $1 $(disp "$2")"
  CONFIG_FILES="$CONFIG_FILES$2"$'\n'
  local base=${2##*/}
  rule_list="$rule_list${base%.*}"$'\t'"$(disp "$2")"$'\n'
}
profile_rules="" # rule<TAB>name<TAB>profile
while IFS= read -r p; do
  [ -d "$p/rules" ] || continue
  while IFS= read -r f; do
    add_rule claude "$f"
    rel=${f#"$p/rules/"}
    profile_rules="${profile_rules}rule"$'\t'"${rel%.md}"$'\t'"$(disp "$p")"$'\n'
  done < <(find -H "$p/rules" -name '*.md')
done <<<"$PROFILES"
if [ -n "$REPO" ]; then
  [ -d "$REPO/.claude/rules" ] && while IFS= read -r f; do add_rule claude "$f"; done < <(find -H "$REPO/.claude/rules" -name '*.md')
  [ -d "$REPO/.cursor/rules" ] && while IFS= read -r f; do add_rule cursor "$f"; done < <(find -H "$REPO/.cursor/rules" \( -name '*.mdc' -o -name '*.md' \))
  [ -f "$REPO/AGENTS.md" ] && add_rule agents "$REPO/AGENTS.md"
  [ -f "$REPO/CONTRIBUTING.md" ] && add_rule contributing "$REPO/CONTRIBUTING.md"
fi
while IFS= read -r line; do [ -n "$line" ] && emit RULES "$line"; done < <(
  printf '%s' "$rule_list" | sort | awk -F'\t' '
    $1 == prev { files = files " " $2; n++; next }
    { if (n > 1) print "SAME_RULE_NAME " prev " " files; prev = $1; files = $2; n = 1 }
    END { if (n > 1) print "SAME_RULE_NAME " prev " " files }')

# --- skills ---
skill_list="" # name<TAB>checksum<TAB>display path
profile_skills=""
while IFS= read -r p; do
  [ -d "$p/skills" ] || continue
  for e in "$p"/skills/*; do
    [ -e "$e" ] || [ -L "$e" ] || continue
    name=${e##*/}
    if [ -L "$e" ] && [ ! -e "$e" ]; then
      emit SKILLS "BROKEN_SKILL_LINK $(disp "$e") -> $(readlink "$e")"
      continue
    fi
    [ -d "$e" ] || continue
    [ -L "$e" ] && kind=link || kind=dir
    emit SKILLS "SKILL $(disp "$p") $name $kind"
    sum=$({ cksum <"$e/SKILL.md"; } 2>/dev/null || echo none)
    skill_list="$skill_list$name"$'\t'"$sum"$'\t'"$(disp "$e")"$'\n'
    profile_skills="${profile_skills}skill"$'\t'"$name"$'\t'"$(disp "$p")"$'\n'
    [ -f "$WORKFLOWS_SKILLS/$name/SKILL.md" ] && emit SKILLS "SAME_AS_WORKFLOWS_SKILL $(disp "$e") workflows:$name"
  done
done <<<"$PROFILES"
while IFS= read -r line; do [ -n "$line" ] && emit SKILLS "$line"; done < <(
  printf '%s' "$skill_list" | sort | awk -F'\t' '
    function flush() { if (n > 1 && sums > 1) print "DUPLICATE_SKILL " prev " " paths }
    $1 != prev { flush(); prev = $1; paths = ""; n = 0; sums = 0; split("", seen) }
    { paths = paths (n ? " " : "") $3; n++; if (!($2 in seen)) { seen[$2] = 1; sums++ } }
    END { flush() }')

# --- drift between profiles ---
drift() { # stdin: kind<TAB>name<TAB>profile
  sort -u | awk -F'\t' -v all="$ALL_PROFILES" '
    BEGIN { np = split(all, P, ",") }
    { k = $1 "\t" $2; if (!(k in cnt)) order[++m] = k; cnt[k]++; has[k "\t" $3] = 1 }
    END {
      if (np < 2) exit
      for (i = 1; i <= m; i++) {
        k = order[i]; if (cnt[k] >= np) continue
        pr = ""; ms = ""
        for (j = 1; j <= np; j++) {
          if ((k "\t" P[j]) in has) pr = pr (pr == "" ? "" : ",") P[j]
          else ms = ms (ms == "" ? "" : ",") P[j]
        }
        split(k, a, "\t"); print "DRIFT " a[1] " " a[2] " present=" pr " missing=" ms
      }
    }'
}
DRIFT_INPUT="$profile_rules$profile_skills"

# --- settings JSON: plugins, hooks, MCP servers, routing ---
HAS_JQ=0
command -v jq >/dev/null 2>&1 && HAS_JQ=1
jqr() { [ -f "$1" ] && jq -r "$2" "$1" 2>/dev/null | tr -d '\r'; } # jq on Windows ends lines with CRLF
CLONE_READY=0
[ -n "$CLONE" ] && [ -f "$CLONE/plugins/workflows/skills/router/SKILL.md" ] && CLONE_READY=1

dead_path() { # <command>: first absolute or home path in it that does not exist
  case $1 in *CLAUDE_PLUGIN_ROOT*|*CLAUDE_PROJECT_DIR*) return ;; esac
  local tok
  while IFS= read -r tok; do
    tok=${tok#[\"\']}; tok=${tok%[\"\']}
    case $tok in '~/'*|'$HOME/'*|'${HOME}/'*|/*) ;; *) continue ;; esac
    tok=$(expand_path "$tok" /)
    [ -e "$tok" ] || disp "$tok"
    return
  done < <(printf '%s\n' "$1" | grep -oE "\"[^\"]*\"|'[^']*'|[^[:space:]]+")
}

md_closure() { # <CLAUDE.md>: it plus every file it imports, recursively
  local todo="$1"$'\n' done_=$'\n' f ref target
  while [ -n "$todo" ]; do
    f=${todo%%$'\n'*}; todo=${todo#*$'\n'}
    case $done_ in *$'\n'"$f"$'\n'*) continue ;; esac
    done_="$done_$f"$'\n'
    printf '%s\n' "$f"
    while IFS=: read -r _ ref; do
      target=$(import_target "$ref" "$f")
      [ -f "$target" ] && todo="$todo$target"$'\n'
    done < <(imports_of "$f")
  done
}

scan_hooks() { # <settings file> [profile display name]
  local event cmd miss
  while IFS=$'\t' read -r event cmd; do
    [ -n "$event" ] || continue
    emit HOOKS "HOOK $(disp "$1") $event $cmd"
    miss=$(dead_path "$cmd")
    [ -n "$miss" ] && emit HOOKS "DEAD_HOOK $(disp "$1") $event $miss"
    [ -n "${2:-}" ] && DRIFT_INPUT="${DRIFT_INPUT}hook"$'\t'"$event:$cmd"$'\t'"$2"$'\n'
  done < <(jqr "$1" '.hooks // {} | to_entries[] | .key as $e | .value[]? | .hooks[]? | select(.type == "command") | "\($e)\t\(.command | gsub("[\n\t]+"; " "))"')
}

json_files=""
while IFS= read -r p; do json_files="$json_files$p/settings.json"$'\n'"$p/.claude.json"$'\n'; done <<<"$PROFILES"
json_files="$json_files$HOME/.claude.json"$'\n'
[ -n "$REPO" ] && json_files="$json_files$REPO/.mcp.json"$'\n'"$REPO/.claude/settings.json"$'\n'"$REPO/.claude/settings.local.json"$'\n'
json_files=$(printf '%s' "$json_files" | sort -u)
while IFS= read -r f; do [ -f "$f" ] && CONFIG_FILES="$CONFIG_FILES$f"$'\n'; done <<<"$json_files"

INSTALLED="" # profiles with the workflows plugin enabled (known only with jq)
pending_for() { # <profile>: 1 when running from a clone and the plugin is not enabled there
  case $'\n'"$INSTALLED" in *$'\n'"$1"$'\n'*) echo 0; return ;; esac
  echo "$CLONE_READY"
}
status() { if [ "$1" = 1 ]; then echo ok; elif [ "$pending" = 1 ]; then echo NOT_INSTALLED_YET; else echo missing; fi; }

if [ "$HAS_JQ" = 1 ]; then
  while IFS= read -r f; do
    [ -f "$f" ] || continue
    jq empty "$f" >/dev/null 2>&1 || emit PLUGINS "BAD_JSON $(disp "$f")"
  done <<<"$json_files"

  while IFS= read -r p; do
    [ -n "$p" ] || continue
    pd=$(disp "$p")
    settings="$p/settings.json"
    while IFS=$'\t' read -r id on; do
      [ -n "$id" ] || continue
      [ "$on" = true ] && emit PLUGINS "PLUGIN $pd $id enabled" || emit PLUGINS "PLUGIN $pd $id disabled"
    done < <(jqr "$settings" '.enabledPlugins // {} | to_entries[] | "\(.key)\t\(.value)"')
    while IFS= read -r line; do [ -n "$line" ] && emit PLUGINS "DUPLICATE_PLUGIN $pd $line"; done < <(
      jqr "$settings" '.enabledPlugins // {} | to_entries[] | select(.value == true) | .key' | sort |
        awk -F@ '$1 == prev { ids = ids "," $0; n++; next } { if (n > 1) print prev " " ids; prev = $1; ids = $0; n = 1 } END { if (n > 1) print prev " " ids }')
    scan_hooks "$settings" "$pd"
    [ "$(jqr "$settings" '.enabledPlugins["workflows@claude-workflows"] // false')" = true ] && installed=1 || installed=0
    [ "$installed" = 0 ] && [ "$CLONE_READY" = 1 ] && pending=1 || pending=0
    [ "$installed" = 1 ] && INSTALLED="$INSTALLED$p"$'\n'
    emit ROUTING "ROUTER $pd $(status "$installed")"
    if [ "$(jqr "$settings" '.disableAllHooks // false')" = true ]; then
      emit ROUTING "ROUTE_HOOK $pd disabled"
    else
      own=0; jqr "$settings" '.. | .command? // empty' | grep -q route-prompt && own=1
      plugin_hook=$installed
      if [ "$installed" = 1 ]; then
        ipath=$(jqr "$p/plugins/installed_plugins.json" '.plugins["workflows@claude-workflows"][0].installPath // empty')
        [ -n "$ipath" ] && [ ! -f "$ipath/hooks/hooks.json" ] && plugin_hook=0
      fi
      if [ "$plugin_hook" = 1 ] && [ "$own" = 1 ]; then emit ROUTING "ROUTE_HOOK $pd duplicated"
      elif [ "$plugin_hook" = 1 ] || [ "$own" = 1 ]; then emit ROUTING "ROUTE_HOOK $pd ok"
      elif [ "$installed" = 1 ]; then emit ROUTING "ROUTE_HOOK $pd outdated"
      else emit ROUTING "ROUTE_HOOK $pd $(status 0)"; fi
    fi
  done <<<"$PROFILES"
  if [ -n "$REPO" ]; then
    for f in "$REPO/.claude/settings.json" "$REPO/.claude/settings.local.json"; do scan_hooks "$f"; done
  fi
  while IFS= read -r f; do
    while IFS= read -r name; do [ -n "$name" ] && emit MCP "MCP $(disp "$f") $name"; done < <(jqr "$f" '.mcpServers // {} | keys[]')
  done < <({ while IFS= read -r p; do echo "$p/.claude.json"; done <<<"$PROFILES"; echo "$HOME/.claude.json"; [ -n "$REPO" ] && echo "$REPO/.mcp.json"; } | sort -u)
else
  for s in PLUGINS HOOKS MCP ROUTING; do emit "$s" "NEEDS_JQ $s"; done
fi

while IFS= read -r p; do
  [ -n "$p" ] || continue
  pd=$(disp "$p")
  pending=$(pending_for "$p")
  blocks=0 imported=0
  if [ -f "$p/CLAUDE.md" ]; then
    while IFS= read -r f; do
      blocks=$((blocks + $(grep -c 'claude-workflows:start' "$f")))
      grep -q '^@workflows.local.md' "$f" && imported=1
    done < <(md_closure "$p/CLAUDE.md")
  fi
  if [ "$blocks" -gt 1 ]; then emit ROUTING "MANAGED_BLOCK $pd duplicated"
  else emit ROUTING "MANAGED_BLOCK $pd $(status "$blocks")"; fi
  emit ROUTING "LOCAL_IMPORT $pd $(status "$imported")"
done <<<"$PROFILES"

while IFS= read -r line; do [ -n "$line" ] && emit DRIFT "$line"; done < <(printf '%s' "$DRIFT_INPUT" | drift)

# --- secrets (file, line and kind only) ---
is_tracked() { # <file>: committed in whatever git repo really holds it, following symlinks
  local f=$1 n=0 link dir
  while [ -L "$f" ] && [ $n -lt 20 ]; do
    link=$(readlink "$f")
    case $link in /*) f=$link ;; *) f=$(dirname "$f")/$link ;; esac
    n=$((n + 1))
  done
  dir=$(cd -P "$(dirname "$f")" 2>/dev/null && pwd) || return 1
  git -C "$dir" ls-files --error-unmatch -- "${f##*/}" >/dev/null 2>&1
}
[ -n "$REPO" ] && for f in "$REPO"/*.md; do [ -f "$f" ] && CONFIG_FILES="$CONFIG_FILES$f"$'\n'; done
while IFS= read -r f; do
  [ -f "$f" ] || continue
  seen=" "
  for kind in $SECRET_KINDS; do
    re="re_$kind"
    while IFS= read -r n; do
      case $seen in *" $n "*) continue ;; esac
      seen="$seen$n "
      is_tracked "$f" && t=tracked || t=untracked
      emit SECRETS "SECRET $(disp "$f"):$n $kind $t"
    done < <(grep -nE -e "${!re}" "$f" | cut -d: -f1)
  done
done < <(printf '%s' "$CONFIG_FILES" | sort -u)

# --- remembered decisions, then print ---
DECISIONS=$(while IFS= read -r p; do
  [ -f "$p/workflows.audit-decisions" ] && grep -vE '^[[:space:]]*(#|$)' "$p/workflows.audit-decisions" | sed -E 's/[[:space:]]+#.*$//; s/[[:space:]]+$//'
done <<<"$PROFILES" | sort -u)

apply_decisions() {
  local line d
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if [ -n "$DECISIONS" ]; then
      while IFS= read -r d; do
        case $line in SECRET\ *) break ;; esac
        rest=${line#"$d "}
        case $line in
          "$d") line="MUTED $d"; break ;;
          "$d "*) case $rest in present=*|*\ *) ;; *) line="MUTED $d"; break ;; esac ;;
        esac
        case $line in "$d present="*) line="MUTED $d"; break ;; esac
      done <<<"$DECISIONS"
    fi
    printf '%s\n' "$line"
  done
}

FINDING_CODES="BROKEN_IMPORT LARGE_CLAUDE_MD SAME_RULE_NAME BROKEN_SKILL_LINK DUPLICATE_SKILL SAME_AS_WORKFLOWS_SKILL DRIFT BAD_JSON DUPLICATE_PLUGIN DEAD_HOOK SECRET"
report=$(for s in $SECTIONS; do
  echo "== $s"
  v="out_$s"
  printf '%s' "${!v}" | apply_decisions | sort
done)
{
  printf '%s\n' "$report"
  echo "== SUMMARY"
  printf '%s\n' "$report" | awk -v codes="$FINDING_CODES" '
    BEGIN { n = split(codes, C, " "); for (i = 1; i <= n; i++) want[C[i]] = 1 }
    /^== / { sec = $2; next }
    $1 == "MUTED" { muted++; next }
    $1 in want { c[$1]++ }
    sec == "ROUTING" && ($NF == "missing" || $NF == "disabled" || $NF == "duplicated" || $NF == "outdated") { c["ROUTING"]++ }
    END { for (k in c) print "COUNT " k " " c[k]; print "COUNT MUTED " muted + 0 }' | sort
} | mask
