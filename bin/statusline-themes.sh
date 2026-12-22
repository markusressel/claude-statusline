#!/bin/bash
# Renders the status line in every theme with sample data: one row under pace, one over.
# Pass theme names to render only those.
script="$(cd "$(dirname "$0")" && pwd)/statusline.sh"
now=$(date +%s)

# A home directory of its own, so that no real session, setting or usage data shows up
demo=$(mktemp -d)
trap 'rm -rf "$demo"' EXIT
project="$demo/my-project"
mkdir -p "$demo/.claude/sessions" "$demo/cache" "$project"
git -C "$project" init -q -b main
touch "$project/changed"
echo '{"pid":12345,"sessionId":"demo","name":"my-project-3f"}' > "$demo/.claude/sessions/12345.json"
echo '{"modelSettings":{"claude-opus-5-5":{"autoCompactWindow":400000}}}' > "$demo/.claude/settings.json"
# Counts as a request to the usage API made just now, so the script doesn't make one
touch "$demo/cache/statusline-usage-attempt-default"

input=$(cat <<JSON
{"session_id":"demo","cwd":"$project","model":{"id":"claude-opus-5-5","display_name":"Opus 5.5"},
 "effort":{"level":"high"},"cost":{"total_duration_ms":4980000},
 "context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":124000}},
 "rate_limits":{"five_hour":{"used_percentage":18,"resets_at":$((now+9030))},
                "seven_day":{"used_percentage":66,"resets_at":$((now+266000))}}}
JSON
)
[ $# -eq 0 ] && set -- catppuccin-mocha tokyo-night nord gruvbox-dark dracula
for theme in "$@"; do
    printf '\n\033[1m── %s\033[0m\n' "$theme"
    echo "$input" | HOME="$demo" STATUSLINE_CACHE_DIR="$demo/cache" STATUSLINE_THEME=$theme \
        COLUMNS=${COLUMNS:-120} bash "$script"
    echo
done
