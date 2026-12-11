#!/bin/bash
# Renders the status line in every theme with sample data: one row under pace, one over.
now=$(date +%s)
# a live session, so the peer name shows (ls -t: newest first; the names are uuids)
# shellcheck disable=SC2012
session=$(ls -t "$HOME"/.claude/sessions/*.json 2>/dev/null | head -1)
sid=$(jq -r '.sessionId // "none"' "$session" 2>/dev/null)
scwd=$(jq -r '.cwd // empty' "$session" 2>/dev/null); scwd=${scwd:-$HOME}
input=$(cat <<JSON
{"session_id":"$sid","cwd":"$scwd","model":{"id":"claude-opus-5-5","display_name":"Opus 5.5"},
 "context_window":{"context_window_size":1000000,"current_usage":{"input_tokens":124000}},
 "rate_limits":{"five_hour":{"used_percentage":3,"resets_at":$((now+14800))},
                "seven_day":{"used_percentage":66,"resets_at":$((now+266000))}}}
JSON
)
for theme in catppuccin-mocha tokyo-night nord gruvbox-dark dracula; do
    printf '\n\033[1m── %s\033[0m\n' "$theme"
    echo "$input" | STATUSLINE_THEME=$theme COLUMNS=${COLUMNS:-120} bash "$HOME/.claude/statusline.sh"
    echo
done
