#!/bin/bash
set -f

input=$(cat)

if [ -z "$input" ]; then
    printf "Claude"
    exit 0
fi

# ── Colors ──────────────────────────────────────────────
# Theme: every color of the status line, by role. Pick one with STATUSLINE_THEME
# (catppuccin-mocha, tokyo-night, nord, gruvbox-dark, dracula); preview them all with statusline-themes.sh.
theme="${STATUSLINE_THEME:-catppuccin-mocha}"
fg() { local h=${1#\#}; printf '\033[38;2;%d;%d;%dm' $((16#${h:0:2})) $((16#${h:2:2})) $((16#${h:4:2})); }
set_theme() {
    #     model  folder peer   branch dirty  text   muted  ok     warn   serious crit  track  shared headroom marker  ctx   current weekly extra
    local -a t
    case "$1" in
        tokyo-night)
            t=(7aa2f7 7dcfff bb9af7 9ece6a f7768e c0caf5 565f89 9ece6a e0af68 ff9e64 f7768e 3b4261 737aa2 4a6136 c0caf5 73daca 2ac3de 9d7cd8 c0caf5) ;;
        nord)
            t=(88c0d0 81a1c1 b48ead a3be8c bf616a d8dee9 616e88 a3be8c ebcb8b d08770 bf616a 3b4252 677691 4e5d48 eceff4 8fbcbb 5e81ac b48ead d8dee9) ;;
        gruvbox-dark)
            t=(83a598 8ec07c d3869b b8bb26 fb4934 ebdbb2 928374 b8bb26 fabd2f fe8019 fb4934 504945 7c6f64 57591a fbf1c7 689d6a 458588 b16286 a89984) ;;
        dracula)
            t=(bd93f9 8be9fd ff79c6 50fa7b ff5555 f8f8f2 6272a4 50fa7b f1fa8c ffb86c ff5555 44475a 6272a4 2f6b40 f8f8f2 8be9fd bd93f9 ff79c6 f1fa8c) ;;
        *)  # catppuccin-mocha
            t=(89b4fa 74c7ec cba6f7 a6e3a1 f38ba8 cdd6f4 7f849c a6e3a1 f9e2af fab387 f38ba8 45475a 7f849c 4b6648 cdd6f4 94e2d5 b4befe f5c2e7 f2cdcd) ;;
    esac
    c_model=$(fg "${t[0]}");  c_folder=$(fg "${t[1]}");  c_peer=$(fg "${t[2]}")
    c_branch=$(fg "${t[3]}"); c_dirty=$(fg "${t[4]}");   c_text=$(fg "${t[5]}"); c_muted=$(fg "${t[6]}")
    c_ok=$(fg "${t[7]}");     c_warn=$(fg "${t[8]}");    c_serious=$(fg "${t[9]}"); c_crit=$(fg "${t[10]}")
    c_track=$(fg "${t[11]}"); c_shared=$(fg "${t[12]}"); c_headroom=$(fg "${t[13]}"); c_marker="\033[1m$(fg "${t[14]}")"
    ctx_hue="\033[1m$(fg "${t[15]}")"; current_hue="\033[1m$(fg "${t[16]}")"
    weekly_hue="\033[1m$(fg "${t[17]}")"; extra_hue="\033[1m$(fg "${t[18]}")"
}
set_theme "$theme"
reset='\033[0m'

# The time of this run, and where the usage caches live. The tests pin both.
now_ts=${STATUSLINE_NOW:-$(date +%s)}
cache_dir=${STATUSLINE_CACHE_DIR:-/tmp/claude}

sep=" ${c_muted}│${reset} "

# ── Helpers ─────────────────────────────────────────────
color_for_pct() {
    local pct=$1
    if [ "$pct" -ge 90 ]; then printf '%s' "$c_crit"
    elif [ "$pct" -ge 70 ]; then printf '%s' "$c_serious"
    elif [ "$pct" -ge 50 ]; then printf '%s' "$c_warn"
    else printf '%s' "$c_ok"
    fi
}

# How far over pace: yellow under 10 points, orange from 10, red from 25
color_for_overage() {
    local over=$1
    if [ "$over" -ge 25 ]; then printf '%s' "$c_crit"
    elif [ "$over" -ge 10 ]; then printf '%s' "$c_serious"
    else printf '%s' "$c_warn"
    fi
}

# Meter bar (after the dataviz meter and Stephen Few's bullet graph): flat braille cells,
# 2 steps per cell (⡇ half, ⣿ full) on a dim ⣀ track. The whole fill wears one color, the
# state of the value (color_for_pct). An optional third argument draws a bright │ marker at
# that percentage, for the pace of a rate-limit window, and shifts the focus to the gap
# between pace and value: the fill up to the marker turns dim gray (on pace), fill past it
# takes the overage color (color_for_overage), and empty track before it turns dim green
# (headroom under pace).
build_bar() {
    local pct=$1
    local width=$2
    local marker=$3
    [ "$pct" -lt 0 ] 2>/dev/null && pct=0
    [ "$pct" -gt 100 ] 2>/dev/null && pct=100

    local fill track=$c_track mark=$c_marker shared=$c_shared headroom=$c_headroom
    fill=$(color_for_pct "$pct")
    local steps=$(( (pct * width * 2 + 50) / 100 ))
    local marker_cell=-1
    if [ -n "$marker" ] && [ "$marker" -ge 0 ] 2>/dev/null; then
        [ "$marker" -gt 100 ] && marker=100
        marker_cell=$(( marker * width / 100 ))
        [ "$pct" -gt "$marker" ] && fill=$(color_for_overage $(( pct - marker )))
        [ "$marker_cell" -ge "$width" ] && marker_cell=$(( width - 1 ))
    fi
    local out="" i cell
    for ((i=0; i<width; i++)); do
        cell=$(( steps - 2 * i ))
        if [ "$i" -eq "$marker_cell" ]; then
            out+="${mark}│"
        elif [ "$cell" -ge 1 ]; then
            local color=$fill ch=⣿
            [ "$cell" -eq 1 ] && ch=⡇
            [ "$i" -lt "$marker_cell" ] && color=$shared
            out+="${color}${ch}"
        elif [ "$i" -lt "$marker_cell" ]; then
            out+="${headroom}⣀"
        else
            out+="${track}⣀"
        fi
    done
    printf '%b' "${out}${reset}"
}

# "30+" in the overage color when usage is over pace, nothing otherwise
# $1 used percent, $2 pace percent
pace_text() {
    local used=$1 pace=$2
    [ -z "$pace" ] && return
    local diff=$(( used - pace ))
    [ "$diff" -gt 0 ] && printf '%b' " $(color_for_overage "$diff")${diff}+${reset}"
    return 0
}

# How far into a rate-limit window we are, in percent: $1 reset epoch, $2 window length in seconds
window_elapsed_pct() {
    local epoch=$1 length=$2
    [ -z "$epoch" ] || [ "$epoch" = "null" ] || [ "$epoch" = "0" ] && return
    local left=$(( epoch - now_ts ))
    [ "$left" -lt 0 ] && left=0
    [ "$left" -gt "$length" ] && left=$length
    printf '%d' $(( (length - left) * 100 / length ))
}

# 87k, 400k, 1.0M
format_tokens() {
    local n=$1
    if [ "$n" -ge 1000000 ]; then
        printf "%d.%dM" "$(( n / 1000000 ))" "$(( n % 1000000 / 100000 ))"
    elif [ "$n" -ge 1000 ]; then
        printf "%dk" "$(( (n + 500) / 1000 ))"
    else
        printf "%d" "$n"
    fi
}

# Time left until a time, in compact units: "3d1h", "2h30m", "45m", "0m" once passed
format_relative() {
    local epoch=$1
    [ -z "$epoch" ] || [ "$epoch" = "null" ] || [ "$epoch" = "0" ] && return
    local diff=$(( epoch - now_ts ))
    [ "$diff" -lt 0 ] && diff=0
    local d=$(( diff / 86400 )) h=$(( diff % 86400 / 3600 )) m=$(( diff % 3600 / 60 ))
    if [ "$d" -gt 0 ]; then printf "%dd%dh" "$d" "$h"
    elif [ "$h" -gt 0 ]; then printf "%dh%02dm" "$h" "$m"
    else printf "%dm" "$m"
    fi
}

format_epoch_time() {
    local epoch=$1
    local style=$2
    [ -z "$epoch" ] || [ "$epoch" = "null" ] || [ "$epoch" = "0" ] && return

    local result=""
    case "$style" in
        time)
            result=$(date -j -r "$epoch" +"%l:%M%p" 2>/dev/null)
            [ -z "$result" ] && result=$(date -d "@$epoch" +"%l:%M%P" 2>/dev/null)
            result=$(echo "$result" | sed 's/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
            ;;
        datetime)
            result=$(date -j -r "$epoch" +"%b %-d, %l:%M%p" 2>/dev/null)
            [ -z "$result" ] && result=$(date -d "@$epoch" +"%b %-d, %l:%M%P" 2>/dev/null)
            result=$(echo "$result" | sed 's/  / /g; s/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
            ;;
        *)
            result=$(date -j -r "$epoch" +"%b %-d" 2>/dev/null)
            [ -z "$result" ] && result=$(date -d "@$epoch" +"%b %-d" 2>/dev/null)
            result=$(echo "$result" | tr '[:upper:]' '[:lower:]')
            ;;
    esac
    printf "%s" "$result"
}

iso_to_epoch() {
    local iso_str="$1"

    local epoch
    epoch=$(date -d "${iso_str}" +%s 2>/dev/null)
    if [ -n "$epoch" ]; then
        echo "$epoch"
        return 0
    fi

    local stripped="${iso_str%%.*}"
    stripped="${stripped%%Z}"
    stripped="${stripped%%+*}"
    stripped="${stripped%%-[0-9][0-9]:[0-9][0-9]}"

    if [[ "$iso_str" == *"Z"* ]] || [[ "$iso_str" == *"+00:00"* ]] || [[ "$iso_str" == *"-00:00"* ]]; then
        epoch=$(env TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
        [ -z "$epoch" ] && epoch=$(env TZ=UTC date -d "${stripped/T/ }" +%s 2>/dev/null)
    else
        epoch=$(date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
        [ -z "$epoch" ] && epoch=$(date -d "${stripped/T/ }" +%s 2>/dev/null)
    fi

    if [ -n "$epoch" ]; then
        echo "$epoch"
        return 0
    fi

    return 1
}

# ── Extract JSON data ───────────────────────────────────
# The same script serves Claude Code and agy (Antigravity CLI); agy marks its input with
# "product": "antigravity" and differs in where it keeps effort, session start and quota.
is_agy=false
[ "$(echo "$input" | jq -r '.product // empty')" = "antigravity" ] && is_agy=true

model_name=$(echo "$input" | jq -r '.model.display_name // "Claude"')

size=$(echo "$input" | jq -r '.context_window.context_window_size // 200000')
[ "$size" -eq 0 ] 2>/dev/null && size=200000

input_tokens=$(echo "$input" | jq -r '.context_window.current_usage.input_tokens // 0')
cache_create=$(echo "$input" | jq -r '.context_window.current_usage.cache_creation_input_tokens // 0')
cache_read=$(echo "$input" | jq -r '.context_window.current_usage.cache_read_input_tokens // 0')
current=$(( input_tokens + cache_create + cache_read ))

effort=$(echo "$input" | jq -r '(.effort | if type == "object" then .level else . end) // .model.effort // empty' 2>/dev/null)
settings_path="$HOME/.claude/settings.json"
if $is_agy; then
    # agy names the model with its effort, "Gemini 4 Hydrogen (High)"; the effort has its own slot
    [ -n "$effort" ] && model_name=$(echo "$model_name" | sed -E "s/ \\(${effort}\\)$//I")
    [ -z "$effort" ] && effort="default"
fi
[ -z "$effort" ] && effort="$CLAUDE_EFFORT"
if [ -z "$effort" ] && [ -f "$settings_path" ]; then
    effort=$(jq -r '.effortLevel // "default"' "$settings_path" 2>/dev/null)
fi
[ -z "$effort" ] && effort="default"

# ── LINE 1: Model │ Context % │ Directory (branch) │ Session │ Effort ──
cwd=$(echo "$input" | jq -r '.cwd // ""')
[ -z "$cwd" ] || [ "$cwd" = "null" ] && cwd=$(pwd)
dirname=$(basename "$cwd")

git_branch=""
git_dirty=""
if git -C "$cwd" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git_branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null)
    if [ -n "$(git -C "$cwd" --no-optional-locks status --porcelain 2>/dev/null)" ]; then
        git_dirty="*"
    fi
fi

session_duration=""
start_epoch=""
session_start=$(echo "$input" | jq -r '.session.start_time // empty')
if [ -n "$session_start" ] && [ "$session_start" != "null" ]; then
    start_epoch=$(iso_to_epoch "$session_start")
elif $is_agy; then
    # agy sends no start time: use the birth time of the conversation's database
    conversation_id=$(echo "$input" | jq -r '.conversation_id // empty')
    conversation_db="$HOME/.gemini/antigravity-cli/conversations/${conversation_id}.db"
    if [ -n "$conversation_id" ] && [ -f "$conversation_db" ]; then
        start_epoch=$(stat -c %W "$conversation_db" 2>/dev/null || stat -f %B "$conversation_db" 2>/dev/null)
        [ "$start_epoch" -gt 0 ] 2>/dev/null || start_epoch=""
    fi
else
    # Claude Code sends how long the session has been running instead of a start time
    duration_s=$(echo "$input" | jq -r '.cost.total_duration_ms // empty | . / 1000 | floor')
    [ -n "$duration_s" ] && start_epoch=$(( now_ts - duration_s ))
fi
if [ -n "$start_epoch" ]; then
    if [ -n "$start_epoch" ]; then
        now_epoch=$now_ts
        elapsed=$(( now_epoch - start_epoch ))
        if [ "$elapsed" -ge 3600 ]; then
            session_duration="$(( elapsed / 3600 ))h$(( (elapsed % 3600) / 60 ))m"
        elif [ "$elapsed" -ge 60 ]; then
            session_duration="$(( elapsed / 60 ))m"
        else
            session_duration="${elapsed}s"
        fi
    fi
fi

skip_perms=""
parent_cmd=$(ps -o args= -p "$PPID" 2>/dev/null)
if [[ "$parent_cmd" == *"--dangerously-skip-permissions"* ]]; then
    skip_perms="⚡  "
fi

# Peer name (what SendMessage addresses), from the session registry ~/.claude/sessions/<pid>.json.
# It starts as "<dirname>-<suffix>": then the directory slot shows it whole, the suffix in magenta.
# Claude Code replaces it with a generated title later, so the PID is shown too: it stays the same
# while the session runs, and it leads to the session's socket address in the registry.
peer_name=""
peer_pid=""
peer_line=""
session_id=$(echo "$input" | jq -r '.session_id // empty')
if [ -n "$session_id" ] && ! $is_agy; then
    set +f
    session_files=("$HOME"/.claude/sessions/*.json)
    set -f
    # A crashed session can leave its file behind: the most recently updated one wins
    peer=$(jq -r --arg id "$session_id" \
        'select(.sessionId == $id) | "\(.updatedAt // 0)\t\(.pid // "")\t\(.name // "")"' \
        "${session_files[@]}" 2>/dev/null | sort -rn | head -1)
    peer=${peer#*$'\t'}
    peer_pid=${peer%%$'\t'*}
    peer_name=${peer#*$'\t'}
fi
peer_id=""
[ -n "$peer_pid" ] && peer_id=" ${c_muted}#${peer_pid}${reset}"
dir_label="${c_folder}${dirname}${reset}"
if [ -n "$peer_name" ]; then
    if [[ "$peer_name" == "$dirname"-* ]]; then
        dir_label="${c_folder}${dirname}${c_peer}${peer_name#"$dirname"}${reset}"
    else
        peer_line="${c_peer}@${peer_name}${reset}${peer_id}"
    fi
fi
[ -z "$peer_line" ] && dir_label+="$peer_id"

line1="${c_model}${model_name}${reset}"
line1+="${sep}"
line1+="${skip_perms}${dir_label}"
if [ -n "$git_branch" ]; then
    line1+=" ${c_branch}(${git_branch}${c_dirty}${git_dirty}${c_branch})${reset}"
fi
if [ -n "$session_duration" ]; then
    line1+="${sep}"
    line1+="${c_muted}⏱ ${reset}${c_text}${session_duration}${reset}"
fi
line1+="${sep}"
case "$effort" in
    max|xhigh|high) line1+="${c_peer}● ${effort}${reset}" ;;
    medium) line1+="${c_muted}◑ ${effort}${reset}" ;;
    low)    line1+="${c_muted}◔ ${effort}${reset}" ;;
    *)      line1+="${c_muted}◑ ${effort}${reset}" ;;
esac

# ── Rate limits from stdin (used when there is no fresh API data, see below) ──
has_stdin_rates=false
five_hour_pct=""
five_hour_reset_epoch=""
seven_day_pct=""
seven_day_reset_epoch=""

stdin_five_pct=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
stdin_seven_pct=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
if [ -n "$stdin_five_pct" ]; then
    has_stdin_rates=true
    five_hour_pct=$(printf "%.0f" "$stdin_five_pct")
    five_hour_reset_epoch=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
fi
if [ -n "$stdin_seven_pct" ]; then
    has_stdin_rates=true
    seven_day_pct=$(printf "%.0f" "$stdin_seven_pct")
    seven_day_reset_epoch=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')
fi

# ── agy: quota buckets from stdin, kept between runs ───
# agy sends "quota" only once it has fetched it, and not on every run, so the last seen
# buckets are cached. Each bucket has the fraction left and the reset time.
if $is_agy; then
    mkdir -p "$cache_dir"
    agy_quota_file="$cache_dir/statusline-agy-quota-$(id -u).json"
    agy_quota=$(echo "$input" | jq -c '.quota // empty | select(length > 0)')
    if [ -n "$agy_quota" ]; then
        echo "$agy_quota" > "$agy_quota_file"
    elif [ -f "$agy_quota_file" ]; then
        agy_quota=$(cat "$agy_quota_file" 2>/dev/null)
    fi
    if [ -n "$agy_quota" ]; then
        read -r five_hour_pct five_hour_reset_iso seven_day_pct seven_day_reset_iso < <(echo "$agy_quota" | jq -r '
            def used: if .remaining_fraction == null then "-" else ((1 - .remaining_fraction) * 100 | round | tostring) end;
            [(.["gemini-5h"] | if . then used else "-" end), (.["gemini-5h"].reset_time // "-"),
             (.["gemini-weekly"] | if . then used else "-" end), (.["gemini-weekly"].reset_time // "-")] | @tsv')
        [ "$five_hour_pct" = "-" ] && five_hour_pct=""
        [ "$five_hour_reset_iso" = "-" ] && five_hour_reset_iso=""
        [ "$seven_day_pct" = "-" ] && seven_day_pct=""
        [ "$seven_day_reset_iso" = "-" ] && seven_day_reset_iso=""
        [ -n "$five_hour_reset_iso" ] && five_hour_reset_epoch=$(iso_to_epoch "$five_hour_reset_iso")
        [ -n "$seven_day_reset_iso" ] && seven_day_reset_epoch=$(iso_to_epoch "$seven_day_reset_iso")
        # A cached bucket whose window has reset since is empty again, and its next reset is unknown
        if [ -n "$five_hour_reset_epoch" ] && [ "$five_hour_reset_epoch" -le "$now_ts" ]; then
            five_hour_pct=0; five_hour_reset_epoch=""
        fi
        if [ -n "$seven_day_reset_epoch" ] && [ "$seven_day_reset_epoch" -le "$now_ts" ]; then
            seven_day_pct=0; seven_day_reset_epoch=""
        fi
    fi
fi

# ── API call (cached, shared by all sessions) ──────────
# The rate limits on stdin are those of the session's last response, so an idle session gets old
# numbers however often the script runs. Fresh API data wins over them.
account_id=$(jq -r '.oauthAccount.accountUuid // "default"' "$HOME/.claude.json" 2>/dev/null)
[ -z "$account_id" ] && account_id="default"
cache_file="$cache_dir/statusline-usage-cache-${account_id}.json"
attempt_file="$cache_dir/statusline-usage-attempt-${account_id}"
cache_max_age=60
cache_fresh_age=180
mkdir -p "$cache_dir"

usage_data=""
extra_enabled="false"

if ! $is_agy; then
    needs_refresh=true

    if [ -f "$attempt_file" ]; then
        attempt_mtime=$(stat -c %Y "$attempt_file" 2>/dev/null || stat -f %m "$attempt_file" 2>/dev/null)
        now=$(date +%s)
        attempt_age=$(( now - attempt_mtime ))
        if [ "$attempt_age" -lt "$cache_max_age" ]; then
            needs_refresh=false
            [ -f "$cache_file" ] && usage_data=$(cat "$cache_file" 2>/dev/null)
        fi
    fi

    if $needs_refresh; then
        token=""
        if [ -n "$CLAUDE_CODE_OAUTH_TOKEN" ]; then
            token="$CLAUDE_CODE_OAUTH_TOKEN"
        elif command -v security >/dev/null 2>&1; then
            blob=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null)
            if [ -n "$blob" ]; then
                token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
            fi
        fi
        if [ -z "$token" ] || [ "$token" = "null" ]; then
            creds_file="${HOME}/.claude/.credentials.json"
            if [ -f "$creds_file" ]; then
                token=$(jq -r '.claudeAiOauth.accessToken // empty' "$creds_file" 2>/dev/null)
            fi
        fi
        if [ -z "$token" ] || [ "$token" = "null" ]; then
            if command -v secret-tool >/dev/null 2>&1; then
                blob=$(timeout 2 secret-tool lookup service "Claude Code-credentials" 2>/dev/null)
                if [ -n "$blob" ]; then
                    token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
                fi
            fi
        fi

        if [ -n "$token" ] && [ "$token" != "null" ]; then
            touch "$attempt_file"
            response=$(curl -s --max-time 5 \
                -H "Accept: application/json" \
                -H "Content-Type: application/json" \
                -H "Authorization: Bearer $token" \
                -H "anthropic-beta: oauth-2025-04-20" \
                -H "User-Agent: claude-code/2.1.34" \
                "https://api.anthropic.com/api/oauth/usage" 2>/dev/null)
            if [ -n "$response" ] && echo "$response" | jq -e 'has("five_hour") or has("seven_day")' >/dev/null 2>&1; then
                usage_data="$response"
                echo "$response" > "$cache_file"
            fi
        fi
        if [ -z "$usage_data" ] && [ -f "$cache_file" ]; then
            usage_data=$(cat "$cache_file" 2>/dev/null)
        fi
    fi

    usage_is_fresh=false
    if [ -f "$cache_file" ]; then
        cache_mtime=$(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null)
        [ $(( $(date +%s) - ${cache_mtime:-0} )) -lt "$cache_fresh_age" ] && usage_is_fresh=true
    fi

    if { $usage_is_fresh || ! $has_stdin_rates; } && [ -n "$usage_data" ] && echo "$usage_data" | jq -e . >/dev/null 2>&1; then
        five_hour_pct=$(echo "$usage_data" | jq -r '.five_hour.utilization // 0' | awk '{printf "%.0f", $1}')
        five_hour_reset_iso=$(echo "$usage_data" | jq -r '.five_hour.resets_at // empty')
        five_hour_reset_epoch=$(iso_to_epoch "$five_hour_reset_iso")
        seven_day_pct=$(echo "$usage_data" | jq -r '.seven_day.utilization // 0' | awk '{printf "%.0f", $1}')
        seven_day_reset_iso=$(echo "$usage_data" | jq -r '.seven_day.resets_at // empty')
        seven_day_reset_epoch=$(iso_to_epoch "$seven_day_reset_iso")
    fi
    if [ -n "$usage_data" ] && echo "$usage_data" | jq -e . >/dev/null 2>&1; then
        extra_enabled=$(echo "$usage_data" | jq -r '.extra_usage.is_enabled // false')
    fi
fi

# ── Rate limit lines ────────────────────────────────────
rate_lines=""
# Wider bars, fitted to the terminal width Claude Code passes in COLUMNS
bar_width=30
[ -z "$COLUMNS" ] && COLUMNS=$(echo "$input" | jq -r '.terminal_width // empty')
if [ -n "$COLUMNS" ] && [ "$COLUMNS" -gt 0 ] 2>/dev/null; then
    fit=$(( COLUMNS - 50 ))
    [ "$fit" -lt "$bar_width" ] && bar_width=$fit
    [ "$bar_width" -lt 10 ] && bar_width=10
fi

# ── Context line: the bar spans up to the auto-compact point (the whole window without one) ──
# The point is modelSettings.<model id>.autoCompactWindow in settings.json, read on every run;
# without one it is the end of the window.
model_id=$(echo "$input" | jq -r '.model.id // empty')
model_id=${model_id%%\[*}
compact_at=""
if [ -n "$model_id" ] && [ -f "$settings_path" ] && ! $is_agy; then
    compact_at=$(jq -r --arg m "$model_id" '.modelSettings[$m].autoCompactWindow // empty' "$settings_path" 2>/dev/null)
fi
if ! [ "$compact_at" -gt 0 ] 2>/dev/null || [ "$compact_at" -gt "$size" ]; then
    compact_at=$size
fi
ctx_pct=$(( current * 100 / compact_at ))
ctx_color=$(color_for_pct "$ctx_pct")
ctx_bar=$(build_bar "$ctx_pct" "$bar_width")
rate_lines+="${ctx_hue}context${reset} ${ctx_bar} ${ctx_color}$(printf "%3d" "$ctx_pct")%${reset} ${c_muted}✍${reset} ${c_text}$(format_tokens "$current")${c_muted}/${reset}${c_text}$(format_tokens "$compact_at")${reset}"
[ "$compact_at" -lt "$size" ] && rate_lines+=" ${c_muted}of $(format_tokens "$size")${reset}"

if [ -n "$five_hour_pct" ]; then
    five_hour_reset=$(format_epoch_time "$five_hour_reset_epoch" "time")
    five_hour_pace=$(window_elapsed_pct "$five_hour_reset_epoch" 18000)
    five_hour_bar=$(build_bar "$five_hour_pct" "$bar_width" "$five_hour_pace")
    five_hour_pct_fmt=$(printf "%3d" "$five_hour_pct")

    [ -n "$rate_lines" ] && rate_lines+="\n"
    rate_lines+="${current_hue}current${reset} ${five_hour_bar} ${current_hue}${five_hour_pct_fmt}%${reset}$(pace_text "$five_hour_pct" "$five_hour_pace")"
    [ -n "$five_hour_reset" ] && rate_lines+=" ${c_muted}⟳${reset} ${c_text}${five_hour_reset}${reset} ${c_muted}($(format_relative "$five_hour_reset_epoch"))${reset}"
fi

if [ -n "$seven_day_pct" ]; then
    seven_day_reset=$(format_epoch_time "$seven_day_reset_epoch" "datetime")
    seven_day_pace=$(window_elapsed_pct "$seven_day_reset_epoch" 604800)
    seven_day_bar=$(build_bar "$seven_day_pct" "$bar_width" "$seven_day_pace")
    seven_day_pct_fmt=$(printf "%3d" "$seven_day_pct")

    [ -n "$rate_lines" ] && rate_lines+="\n"
    rate_lines+="${weekly_hue}weekly${reset}  ${seven_day_bar} ${weekly_hue}${seven_day_pct_fmt}%${reset}$(pace_text "$seven_day_pct" "$seven_day_pace")"
    [ -n "$seven_day_reset" ] && rate_lines+=" ${c_muted}⟳${reset} ${c_text}${seven_day_reset}${reset} ${c_muted}($(format_relative "$seven_day_reset_epoch"))${reset}"
fi

if [ "$extra_enabled" = "true" ] && [ -n "$usage_data" ]; then
    extra_pct=$(echo "$usage_data" | jq -r '.extra_usage.utilization // 0' | awk '{printf "%.0f", $1}')
    extra_used=$(echo "$usage_data" | jq -r '.extra_usage.used_credits // 0' | awk '{printf "%.2f", $1/100}')
    extra_limit=$(echo "$usage_data" | jq -r '.extra_usage.monthly_limit // 0' | awk '{printf "%.2f", $1/100}')
    extra_bar=$(build_bar "$extra_pct" "$bar_width")
    extra_pct_color=$(color_for_pct "$extra_pct")

    extra_reset=$(date -v+1m -v1d +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    if [ -z "$extra_reset" ]; then
        extra_reset=$(date -d "$(date +%Y-%m-01) +1 month" +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
    fi

    [ -n "$rate_lines" ] && rate_lines+="\n"
    rate_lines+="${extra_hue}extra${reset}   ${extra_bar} ${extra_pct_color}\$${extra_used}${c_muted}/${reset}${c_text}\$${extra_limit}${reset} ${c_muted}⟳${reset} ${c_text}${extra_reset}${reset}"
fi

# ── Output ──────────────────────────────────────────────
printf "%b" "$line1"
[ -n "$peer_line" ] && printf "\n%b" "$peer_line"
[ -n "$rate_lines" ] && printf "\n%b" "$rate_lines"

exit 0
