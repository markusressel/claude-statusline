#!/bin/bash
# Snapshot tests for bin/statusline.sh: renders every tests/render/<name>.json and compares
# the output with tests/render/<name>.out. Run with --update to rewrite the snapshots.
#
# Each case runs with a pinned clock, the UTC timezone, a fresh empty HOME and cache directory,
# and "cwd" (written @CWD@ in the fixtures) in a clean git repository on branch main.
# Optional files next to a fixture:
#   <name>.settings.json  copied to $HOME/.claude/settings.json
#   <name>.session.json   copied to $HOME/.claude/sessions/ (the session registry)
#   <name>.cache.json     the agy quota cache from an earlier run
#   <name>.usage.json     the usage API cache, just written
#   <name>.usage-old.json the same, from a long time ago
#   <name>.env            KEY=VALUE lines added to the environment
# STATUSLINE_BASH picks the bash that runs the script (default: bash on the PATH).
set -u
cd "$(dirname "$0")/.." || exit 1
repo=$PWD
update=false
[ "${1:-}" = "--update" ] && update=true

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
project="$work/demo-project"
mkdir -p "$project"
git -C "$project" init -q -b main
git -C "$project" -c user.name=test -c user.email=test@example.com commit -q --allow-empty -m init

strip() { sed $'s/\x1b\\[[0-9;]*m//g'; }

failed=0
count=0
for fixture in tests/render/*.json; do
    case "$fixture" in *.settings.json|*.session.json|*.cache.json|*.usage.json|*.usage-old.json) continue ;; esac
    name=$(basename "$fixture" .json)
    dir="tests/render/$name"
    count=$((count + 1))

    home="$work/home-$name"
    cache="$work/cache-$name"
    mkdir -p "$home/.claude" "$cache"
    [ -f "$dir.settings.json" ] && cp "$dir.settings.json" "$home/.claude/settings.json"
    if [ -f "$dir.session.json" ]; then
        mkdir -p "$home/.claude/sessions"
        cp "$dir.session.json" "$home/.claude/sessions/"
    fi
    usage_cache="$cache/statusline-usage-cache-default.json"
    [ -f "$dir.usage.json" ] && cp "$dir.usage.json" "$usage_cache"
    [ -f "$dir.usage-old.json" ] && cp "$dir.usage-old.json" "$usage_cache" && touch -t 202001010000 "$usage_cache"
    [ -f "$dir.cache.json" ] && cp "$dir.cache.json" "$cache/statusline-agy-quota-$(id -u).json"

    vars=(HOME="$home" STATUSLINE_CACHE_DIR="$cache" STATUSLINE_NOW=1797000000 TZ=UTC
          COLUMNS=120 PATH="$PATH" LC_ALL=C)
    if [ -f "$dir.env" ]; then
        while IFS= read -r line; do
            [ -n "$line" ] && vars+=("$line")
        done < "$dir.env"
    fi

    actual=$(sed "s|@CWD@|$project|g" "$fixture" | (cd "$project" && env -i "${vars[@]}" "${STATUSLINE_BASH:-bash}" "$repo/bin/statusline.sh"))

    if $update; then
        printf '%s\n' "$actual" > "$dir.out"
        echo "updated $name"
    elif [ "$actual" = "$(cat "$dir.out" 2>/dev/null)" ]; then
        echo "ok      $name"
    else
        echo "FAILED  $name"
        # The visible text first; when only the colors differ, the escape codes
        if [ "$(cat "$dir.out" 2>/dev/null | strip)" != "$(printf '%s\n' "$actual" | strip)" ]; then
            diff <(cat "$dir.out" 2>/dev/null | strip) <(printf '%s\n' "$actual" | strip) | sed 's/^/        /'
        else
            echo "        (only colors differ)"
            diff <(cat -v "$dir.out" 2>/dev/null) <(printf '%s\n' "$actual" | cat -v) | sed 's/^/        /'
        fi
        failed=$((failed + 1))
    fi
done

echo
if [ "$failed" -gt 0 ]; then
    echo "$failed of $count cases failed. If the change is intended, run: bash tests/render.sh --update"
    exit 1
fi
echo "all $count cases passed"
