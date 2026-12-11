#!/bin/bash
# Tests for bin/install.js: installs and uninstalls into temporary HOMEs and checks the files
# and settings it leaves behind. agy is "present" only where a case creates
# ~/.gemini/antigravity-cli, because the PATH below leaves out any agy binary.
# The settings hold the literal text $HOME, so single quotes are on purpose here.
# shellcheck disable=SC2016
set -u
cd "$(dirname "$0")/.." || exit 1
repo=$PWD

# A PATH with the installer's tools but without agy
path=""
for tool in node jq curl git which; do
    dir=$(dirname "$(command -v "$tool")")
    [ -e "$dir/agy" ] && { echo "$tool shares $dir with agy; can't hide agy"; exit 1; }
    case ":$path:" in *":$dir:"*) ;; *) path="$path${path:+:}$dir" ;; esac
done

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
failed=0
current=""

new_home() { current="$work/$1"; mkdir -p "$current"; }
install() { HOME="$current" PATH="$path" node "$repo/bin/install.js" "$@" > "$current/log" 2>&1; }
check() {  # check <description> <command...>
    if "${@:2}"; then echo "ok      $current_case: $1"
    else echo "FAILED  $current_case: $1"; sed 's/^/        /' "$current/log"; failed=$((failed + 1)); fi
}
setting() { jq -c "$2" "$current/$1"; }

claude_cmd='"bash \"$HOME/.claude/statusline.sh\""'
agy_cmd='"bash \"$HOME/.gemini/statusline.sh\""'

current_case="default, with agy"
new_home a
mkdir -p "$current/.gemini/antigravity-cli"
echo '{"model":"x","statusLine":{"type":"command","command":"python3 old.py","padding":1}}' \
    > "$current/.gemini/antigravity-cli/settings.json"
install
check "claude script installed" cmp -s bin/statusline.sh "$current/.claude/statusline.sh"
check "agy script installed" cmp -s bin/statusline.sh "$current/.gemini/statusline.sh"
check "claude settings point at it" [ "$(setting .claude/settings.json .statusLine.command)" = "$claude_cmd" ]
check "agy settings point at it" [ "$(setting .gemini/antigravity-cli/settings.json .statusLine.command)" = "$agy_cmd" ]
check "agy keeps other keys" [ "$(setting .gemini/antigravity-cli/settings.json '[.model, .statusLine.padding]')" = '["x",1]' ]
check "old agy block saved" [ "$(setting .gemini/statusline.previous.json .command)" = '"python3 old.py"' ]

current_case="reinstall"
install
check "backs up the installed script" [ -f "$current/.claude/statusline.sh.bak" ]
check "keeps the first saved block" [ "$(setting .gemini/statusline.previous.json .command)" = '"python3 old.py"' ]

current_case="uninstall --agy"
install --uninstall --agy
check "agy block restored" [ "$(setting .gemini/antigravity-cli/settings.json .statusLine)" = '{"type":"command","command":"python3 old.py","padding":1}' ]
check "saved block removed" [ ! -e "$current/.gemini/statusline.previous.json" ]
check "claude untouched" [ "$(setting .claude/settings.json .statusLine.command)" = "$claude_cmd" ]

current_case="uninstall --claude"
rm "$current/.claude/statusline.sh.bak"
install --uninstall --claude
check "claude script removed" [ ! -e "$current/.claude/statusline.sh" ]
check "claude block removed" [ "$(setting .claude/settings.json .statusLine)" = "null" ]

current_case="default, without agy"
new_home b
install
check "claude installed" [ -f "$current/.claude/statusline.sh" ]
check "agy skipped" [ ! -e "$current/.gemini" ]
check "says it skipped agy" grep -q "agy not found" "$current/log"

current_case="--agy only"
new_home c
mkdir -p "$current/.gemini/antigravity-cli"
install --agy
check "agy installed" [ -f "$current/.gemini/statusline.sh" ]
check "claude skipped" [ ! -e "$current/.claude" ]

current_case="claude block with refreshInterval"
new_home d
mkdir -p "$current/.claude"
echo '{"statusLine":{"type":"command","command":"bash \"$HOME/.claude/statusline.sh\"","refreshInterval":60}}' \
    > "$current/.claude/settings.json"
install --claude
check "refreshInterval kept" [ "$(setting .claude/settings.json .statusLine.refreshInterval)" = "60" ]
check "nothing saved for the same command" [ ! -e "$current/.claude/statusline.previous.json" ]

echo
if [ "$failed" -gt 0 ]; then echo "$failed checks failed"; exit 1; fi
echo "all checks passed"
