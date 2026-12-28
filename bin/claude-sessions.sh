#!/bin/bash
# Lists the Claude Code sessions running on this machine, with the details the status line shows.
#
#   claude-sessions.sh              this machine
#   claude-sessions.sh m16 silver   these hosts, over SSH (needs jq there, but not this script)
#
# The number after # is the session's PID, the same one the status line shows. It stays the same
# until the session ends, unlike the name.
# Set CLAUDE_SESSIONS_COLOR to 1 or 0 to force colors on or off.
set -u

color=${CLAUDE_SESSIONS_COLOR:-}
if [ -z "$color" ]; then
    color=0
    [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && color=1
fi

if [ $# -gt 0 ]; then
    failed=0
    for host in "$@"; do
        case "$host" in -*) echo "Usage: $(basename "$0") [ssh-host...]" >&2; exit 2 ;; esac
        ssh -o ConnectTimeout=5 "$host" "CLAUDE_SESSIONS_COLOR=$color bash -s" < "$0" \
            || { echo "$host: could not list the sessions" >&2; failed=1; }
    done
    exit "$failed"
fi

command -v jq >/dev/null || { echo "$(hostname): jq is missing" >&2; exit 1; }

bold="" muted="" green="" yellow="" magenta="" cyan="" reset=""
if [ "$color" = 1 ]; then
    bold=$'\033[1m' muted=$'\033[90m' green=$'\033[32m' yellow=$'\033[33m'
    magenta=$'\033[35m' cyan=$'\033[36m' reset=$'\033[0m'
fi
sep=" ${muted}│${reset} "

# A crashed session can leave its file behind, and its PID can be in use by another process since.
# On Linux, the registry's procStart is the start time in /proc/<pid>/stat.
is_running() {
    local pid=$1 proc_start=$2 stat
    kill -0 "$pid" 2>/dev/null || return 1
    [ -n "$proc_start" ] && [ -r "/proc/$pid/stat" ] || return 0
    stat=$(cat "/proc/$pid/stat" 2>/dev/null)
    # The process name can contain spaces: count the fields after its closing parenthesis
    [ "$(echo "${stat##*) }" | awk '{print $20}')" = "$proc_start" ]
}

format_age() {
    local s=$1
    if [ "$s" -ge 86400 ]; then echo "$(( s / 86400 ))d$(( s % 86400 / 3600 ))h"
    elif [ "$s" -ge 3600 ]; then echo "$(( s / 3600 ))h$(( s % 3600 / 60 ))m"
    else echo "$(( s / 60 ))m"
    fi
}

echo "${bold}$(hostname)${reset}"
now=$(date +%s)
tilde='~'  # in a variable, because bash versions differ in how they expand a ~ in ${x/y/~}
count=0
for file in "$HOME"/.claude/sessions/*.json; do
    [ -f "$file" ] || continue
    # One field per line: read would merge empty tab-separated fields
    { read -r pid; read -r proc_start; read -r session_id; read -r status; read -r started
      read -r cwd; read -r name; } < <(jq -r '.pid, .procStart // "", .sessionId, .status // "unknown",
        ((.startedAt // 0) / 1000 | floor), .cwd // "", (.name // "" | gsub("\n"; " "))' "$file")
    [ -n "$pid" ] || continue
    is_running "$pid" "$proc_start" || continue
    count=$((count + 1))

    # Model, effort and context size come from the last response in the transcript
    model="" effort="" tokens=""
    for transcript in "$HOME"/.claude/projects/*/"$session_id".jsonl; do
        [ -f "$transcript" ] || continue
        IFS='|' read -r model effort tokens < <(tail -n 400 "$transcript" | jq -Rr 'fromjson?
            | select(.type == "assistant" and .isSidechain != true and .message.model != "<synthetic>")
            | "\(.message.model)|\(.effort // "")|\(.message.usage
                | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0))"' | tail -n 1)
    done

    branch=""
    if [ -d "$cwd" ] && branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null); then
        [ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)" ] && branch+="*"
    fi

    status_color=$muted
    case "$status" in idle) status_color=$green ;; busy) status_color=$yellow ;; esac
    printf '\n%s#%s%s %s%s%s %s@%s%s\n' "$bold" "$pid" "$reset" "$status_color" "$status" "$reset" \
        "$magenta" "${name:-unnamed}" "$reset"
    line="  ${cyan}${cwd/#"$HOME"/$tilde}${reset}"
    [ -n "$branch" ] && line+=" ${green}(${branch})${reset}"
    [ -n "$model" ] && line+="${sep}${model#claude-}"
    [ -n "$effort" ] && line+="${sep}${effort}"
    [ -n "$tokens" ] && line+="${sep}context $(( (tokens + 500) / 1000 ))k"
    [ "$started" -gt 0 ] && line+="${sep}⏱ $(format_age $(( now - started )))"
    printf '%s\n' "$line"
done
[ "$count" -eq 0 ] && printf '\nno sessions running\n'
echo
