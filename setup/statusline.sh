#!/usr/bin/env bash
# The claude-workflows status line. Claude Code feeds it a JSON line and draws what it prints.
# One line when there is room, two when there isn't: never a wrapped mess in a narrow pane.
# Needs jq. Set CLAUDE_WORKFLOWS_STATUSLINE_ICONS=0 for plain words instead of Nerd Font icons.

input=$(cat)

# ----- Tokyo Night palette (256-colour, works in any terminal) -----
RESET='\033[0m'
C_CONTEXT='\033[38;5;117m'   # #89ddff  sky     — context %
C_DIR='\033[38;5;111m'       # #7aa2f7  blue    — directory
C_BRANCH='\033[38;5;141m'    # #bb9af7  purple  — git branch
C_MODEL='\033[38;5;189m'     # #c0caf5  fg      — model
C_ACCOUNT='\033[38;5;213m'   # #ff87ff  pink    — claude account
C_USAGE_LOW='\033[38;5;149m'  # #9ece6a  green   — usage: low (plenty left)
C_USAGE_MID='\033[38;5;179m'  # #e0af68  amber   — usage: moderate
C_USAGE_HIGH='\033[38;5;204m' # #f7768e  red     — usage: high (little left)
C_SEP='\033[38;5;240m'        #          dim     — group separator
C_ADVISOR='\033[38;5;80m'     # #7dcfff  cyan    — advisor model + usage

# Nerd Font glyphs as byte escapes (bash 3.2 has no \u). A terminal without such a font draws boxes:
# set CLAUDE_WORKFLOWS_STATUSLINE_ICONS=0 for short words instead.
if [ "${CLAUDE_WORKFLOWS_STATUSLINE_ICONS:-1}" = 0 ]; then
  I_CONTEXT=ctx I_5H=5h I_7D=7d I_DIR=dir I_BRANCH=git I_MODEL=model I_ACCOUNT=as
else
  I_CONTEXT=$'\xf3\xb0\x8d\x9b'
  I_5H=$'\xf3\xb0\x94\x9f'
  I_7D=$'\xf3\xb0\x83\xad'
  I_DIR=$'\xef\x81\xbc'
  I_BRANCH=$'\xef\x84\xa6'
  I_MODEL=$'\xf3\xb0\x9a\xa9'
  I_ACCOUNT=$'\xef\x80\x87'
fi
ELLIPSIS=$'\xe2\x80\xa6'

is_num() { case ${1:-} in ''|*[!0-9.]*|*.*.*) return 1 ;; *) return 0 ;; esac; }
as_epoch() { # seconds since the epoch, from a number or an ISO-8601 time; nothing when neither
  is_num "${1:-}" && { printf '%s' "${1%%.*}"; return 0; }
  date -d "$1" +%s 2>/dev/null && return 0
  date -j -f '%Y-%m-%dT%H:%M:%S' "$(printf '%s' "$1" | cut -c1-19)" +%s 2>/dev/null && return 0
  return 1
}

# One jq call for everything: each program start costs about 0.1s on Windows, and a slow run gets cancelled.
# The last, empty field takes the carriage return jq may add there.
IFS=$'\037' read -r cwd used model transcript_file session_id five_used five_reset week_used _ <<< "$(printf '%s' "$input" | jq -r '[
  .workspace.current_dir // .cwd, .context_window.used_percentage, .model.display_name // .model.id, .transcript_path, .session_id,
  .rate_limits.five_hour.used_percentage, .rate_limits.five_hour.resets_at, .rate_limits.seven_day.used_percentage, ""
] | map(. // "" | tostring) | join("\u001f")')"
home="$HOME"
if command -v cygpath >/dev/null 2>&1; then # Windows sends C:\Users\me, and printf %b would read \f, \n and \t in it as escapes
  cwd=${cwd//\\//} transcript_file=${transcript_file//\\//}
  [ -n "${CLAUDE_CONFIG_DIR:-}" ] && CLAUDE_CONFIG_DIR=${CLAUDE_CONFIG_DIR//\\//}
  home=$(cygpath -m "$HOME")
fi
case $cwd in # only a whole folder name, so /Users/me never shortens /Users/meg
  "$home") display_dir="~" ;;
  "$home"/*) display_dir="~${cwd#"$home"}" ;;
  *) display_dir=$cwd ;;
esac

branch=""
if git_branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null); then
  branch="$git_branch"
else
  branch=$(git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
fi

pretty_model() {
  echo "$1" | sed -E 's/^claude-//; s/-([0-9]+)-([0-9]+)$/ \1.\2/; s/-([0-9]+)$/ \1/' \
    | awk '{ print toupper(substr($0,1,1)) substr($0,2) }'
}

short_tokens() {
  awk -v n="$1" 'BEGIN { if (n >= 1e6) printf "%.1fM", n/1e6; else if (n >= 1e4) printf "%.0fk", n/1e3; else if (n >= 1e3) printf "%.1fk", n/1e3; else printf "%d", n }'
}

advisor_model=""
advisor_calls=0
advisor_tokens=0

# Prints "<calls> <tokens> <last advisor message id>" for transcript bytes from $1 on, skipping message id $2.
count_advisor() {
  tail -c +"$1" "$transcript_file" | grep -F '"advisor_message"' \
    | jq -rs --arg skip "$2" '[.[] | select(.type == "assistant" and .message.id)]
        | (last.message.id // $skip) as $last
        | [.[] | select(.message.id != $skip)] | unique_by(.message.id)
        | [.[].message.usage.iterations[]? | select(.type == "advisor_message")]
        | "\(length) \(map((.input_tokens // 0) + (.output_tokens // 0) + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0)) | add // 0) \($last)"' 2>/dev/null
}

if [ -n "$transcript_file" ] && [ -f "$transcript_file" ]; then
  [ -z "$session_id" ] && session_id=$(basename "$transcript_file" .jsonl)
  cache_file="${TMPDIR:-/tmp}/cc-statusline-advisor-${session_id}"
  size=$(stat -f %z "$transcript_file" 2>/dev/null || stat -c %s "$transcript_file" 2>/dev/null)
  c_size=0; c_model=""; c_last=""
  [ -f "$cache_file" ] && IFS=$'\t' read -r c_size c_model advisor_calls advisor_tokens c_last < "$cache_file"
  [ "${c_size:-0}" -gt "$size" ] 2>/dev/null && { c_size=0; advisor_calls=0; advisor_tokens=0; c_last=""; }

  advisor_model=$(tail -c 400000 "$transcript_file" | tail -n +2 \
    | jq -r 'select(.type == "assistant" and .message.usage) | .advisorModel // "-"' 2>/dev/null | tail -1)
  [ -z "$advisor_model" ] && advisor_model=$c_model

  if [ "${c_size:-0}" -eq 0 ] 2>/dev/null; then
    # First sight of a session: a full scan of a large transcript outlasts the statusline timeout, so run it detached.
    lock="${cache_file}.lock"
    find "$lock" -maxdepth 0 -mmin +2 -exec rmdir {} \; 2>/dev/null
    if mkdir "$lock" 2>/dev/null; then
      (
        read -r n t l <<< "$(count_advisor 1 "")"
        printf '%s\t%s\t%s\t%s\t%s' "$size" "${advisor_model:-?}" "${n:-0}" "${t:-0}" "$l" > "$cache_file"
        rmdir "$lock"
      ) </dev/null >/dev/null 2>&1 &
    fi
  elif [ "$c_size" -lt "$size" ] 2>/dev/null; then
    read -r n t l <<< "$(count_advisor $((c_size + 1)) "$c_last")"
    advisor_calls=$(( ${advisor_calls:-0} + ${n:-0} ))
    advisor_tokens=$(( ${advisor_tokens:-0} + ${t:-0} ))
    { printf '%s\t%s\t%s\t%s\t%s' "$size" "${advisor_model:-?}" "$advisor_calls" "$advisor_tokens" "${l:-$c_last}" > "$cache_file"; } 2>/dev/null
  fi
fi
[ "$advisor_model" = "?" ] && advisor_model=""
if [ -z "$advisor_model" ]; then
  advisor_model=$(jq -r '.advisorModel // empty' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" 2>/dev/null)
fi
[ "$advisor_model" = "-" ] && advisor_model=""

advisor_str=""
if [ -n "$advisor_model" ]; then
  advisor_str="Advisor $(pretty_model "$advisor_model")"
  if [ "${advisor_calls:-0}" -eq 1 ]; then
    advisor_str="${advisor_str} (1 call, $(short_tokens "$advisor_tokens") tokens)"
  elif [ "${advisor_calls:-0}" -gt 1 ]; then
    advisor_str="${advisor_str} (${advisor_calls} calls, $(short_tokens "$advisor_tokens") tokens)"
  fi
fi

level_color() {
  local p
  is_num "${1:-}" || { printf '%s' "$C_USAGE_LOW"; return; }
  p=$(awk -v n="$1" 'BEGIN { printf "%.0f", n }')
  if [ "$p" -ge 80 ]; then printf '%s' "$C_USAGE_HIGH"
  elif [ "$p" -ge 50 ]; then printf '%s' "$C_USAGE_MID"
  else printf '%s' "$C_USAGE_LOW"
  fi
}

# Claude.ai subscription usage — 5-hour window only (from this session's API responses,
# so it is always the active profile's usage). Shows PERCENT USED + a mini bar + reset countdown.
usage_str=""
usage_color=""
is_num "$five_used" || five_used=""
is_num "$week_used" || week_used=""
is_num "$used" || used=""
if [ -n "$five_used" ]; then
  pct=$(awk -v n="$five_used" 'BEGIN { printf "%.0f", n }')

  # 8-cell bar; filled cells scale with usage
  filled=$(awk -v n="$five_used" 'BEGIN { f = int((n/100)*8 + 0.5); if (f>8) f=8; if (f<0) f=0; print f }')
  bar=""
  i=0
  while [ "$i" -lt 8 ]; do
    if [ "$i" -lt "$filled" ]; then bar="${bar}▓"; else bar="${bar}░"; fi
    i=$((i+1))
  done

  usage_color=$(level_color "$pct")

  # Reset countdown from resets_at (unix epoch seconds)
  reset_str=""
  five_reset=$(as_epoch "$five_reset" || true)
  if [ -n "$five_reset" ]; then
    now=$(date +%s)
    delta=$(awk -v r="$five_reset" -v n="$now" 'BEGIN { printf "%.0f", r - n }')
    if [ "$delta" -le 0 ]; then
      reset_str="resetting"
    elif [ "$delta" -ge 3600 ]; then
      reset_str="resets $((delta/3600))h $(((delta%3600)/60))m"
    else
      reset_str="resets $((delta/60))m"
    fi
  fi

  usage_str="${bar} ${pct}%"
  [ -n "$reset_str" ] && usage_str="${usage_str} (${reset_str})"
fi

# 7-day window usage (percent used) — severity-colored, shown after the 5-hour group
week_str=""
week_color=""
if [ -n "$week_used" ]; then
  wpct=$(awk -v n="$week_used" 'BEGIN { printf "%.0f", n }')
  week_color=$(level_color "$wpct")
  week_str="7d ${wpct}%"
fi

# Which profile this session runs in, from CLAUDE_CONFIG_DIR, else from the transcript path.
# A named profile (~/.claude-work) shows its name; the plain ~/.claude shows nothing, since most people have only that one.
account=""
if [ -n "$CLAUDE_CONFIG_DIR" ]; then
  account=$(basename "$CLAUDE_CONFIG_DIR" | sed 's/^\.//')
elif [ -n "$transcript_file" ]; then
  account=$(echo "$transcript_file" | grep -oE '\.(claude[^/]*)' | head -1 | sed 's/^\.//')
fi
account=$(echo "$account" | sed 's/^claude-//')
[ "$account" = claude ] && account=""
CLAUDE_WORKFLOWS_STATUSLINE_PROFILE=${CLAUDE_WORKFLOWS_STATUSLINE_PROFILE:-$account}
account=$CLAUDE_WORKFLOWS_STATUSLINE_PROFILE

parts=""

# Context percentage
if [ -n "$used" ]; then
  parts="${parts}${C_CONTEXT}Context ${used}%${RESET}"
fi

# Rate-limit usage (5-hour window) — right after the context token count
if [ -n "$usage_str" ]; then
  parts="${parts}  ${usage_color}${usage_str}${RESET}"
fi

# 7-day window usage — dim separator, then severity-colored "7d NN%"
if [ -n "$week_str" ]; then
  parts="${parts}  ${C_SEP}·${RESET} ${week_color}${week_str}${RESET}"
fi

# Directory
parts="${parts}  ${C_DIR}${display_dir}${RESET}"

# Branch
if [ -n "$branch" ]; then
  parts="${parts}  ${C_BRANCH}${branch}${RESET}"
fi

# Model
if [ -n "$model" ]; then
  parts="${parts}  ${C_MODEL}${model}${RESET}"
fi

if [ -n "$advisor_str" ]; then
  if [ -n "$model" ]; then
    parts="${parts} ${C_SEP}·${RESET} ${C_ADVISOR}${advisor_str}${RESET}"
  else
    parts="${parts}  ${C_ADVISOR}${advisor_str}${RESET}"
  fi
fi


# Claude account
if [ -n "$account" ]; then
  parts="${parts}  ${C_ACCOUNT}${account}${RESET}"
fi

LC_ALL=en_US.UTF-8
cols=${COLUMNS:-0}
[ "$cols" -gt 0 ] 2>/dev/null || cols=999
# Claude Code pads the bar 2 cells each side (measured: 45 of 49 shown).
width=$(( cols - 4 ))
wide_plain=$(printf "%b" "$parts" | sed $'s/\033\\[[0-9;]*m//g')
if [ "${#wide_plain}" -le "$width" ]; then
  printf "%b" "$parts"
  exit 0
fi

line=""
vis=0
seg() {
  local w=${#2}
  [ "$vis" -gt 0 ] && w=$((w + 2))
  [ $((vis + w)) -gt "$width" ] && return
  [ "$vis" -gt 0 ] && line="${line}  "
  line="${line}$1$2${RESET}"
  vis=$((vis + w))
}
clip() {
  if [ "${#1}" -gt "$2" ]; then printf '%s' "${1:0:$(($2 - 1))}${ELLIPSIS}"; else printf '%s' "$1"; fi
}

reset_short=""
if [ -n "$delta" ]; then
  if [ "$delta" -le 0 ]; then reset_short="now"
  elif [ "$delta" -ge 3600 ]; then reset_short="$((delta/3600))h$(((delta%3600)/60))m"
  else reset_short="$((delta/60))m"
  fi
fi

[ -n "$used" ] && seg "$(level_color "$used")" "$I_CONTEXT ${used}%"
[ -n "$usage_str" ] && seg "$usage_color" "$I_5H $bar ${pct}%${reset_short:+ $reset_short}"
[ -n "$week_str" ] && seg "$week_color" "$I_7D ${wpct}%"
line1=$line

line=""
vis=0
dir_txt="$I_DIR $(clip "$(basename "$display_dir")" $(( width / 3 > 12 ? width / 3 : 12 )))"
model_txt=""
[ -n "$model" ] && model_txt="$I_MODEL ${model%% (*}"
acct_txt=""
[ -n "$account" ] && acct_txt="$I_ACCOUNT $account"
branch_room=$(( width - ${#dir_txt} - ${#acct_txt} - 6 ))
[ "$branch_room" -lt 0 ] && branch_room=0
branch_need=$(( ${#branch} < 12 ? ${#branch} : 12 ))
if [ -n "$branch" ] && [ -n "$model_txt" ]; then
  if [ $(( branch_room - ${#model_txt} - 2 )) -ge "$branch_need" ]; then
    branch_room=$(( branch_room - ${#model_txt} - 2 ))
  else
    model_txt=""
  fi
fi
seg "$C_DIR" "$dir_txt"
[ -n "$branch" ] && [ "$branch_room" -gt 1 ] && seg "$C_BRANCH" "$I_BRANCH $(clip "$branch" "$branch_room")"
[ -n "$model_txt" ] && seg "$C_MODEL" "$model_txt"
[ -n "$acct_txt" ] && seg "$C_ACCOUNT" "$acct_txt"
[ -n "$advisor_str" ] && seg "$C_ADVISOR" "$advisor_str"

printf "%b\n%b" "$line1" "$line"
