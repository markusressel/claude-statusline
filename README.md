# claude-statusline

Configure your Claude Code statusline to show limits, directory and git info

A fork of [nilbuild/claude-statusline](https://github.com/nilbuild/claude-statusline) with meter bars, pace markers and themes.

![demo](./.github/demo.png)

## What this fork changes

- **Meter bars.** Each rate-limit row is a flat braille meter with half-cell steps. The whole fill has one color for its state: ok, warn, serious, critical.
- **Pace markers.** The `current` (5-hour) and `weekly` rows draw a `│` where usage would be if you spent evenly through the window. Usage up to the marker is dim. Usage past it is drawn in an overage color, and the row shows how far over you are, e.g. `10+`. Below pace, the stretch up to the marker is dim green, to show your headroom.
- **Context bar.** A `context` row shows the tokens in the context window against the auto-compact point. The script reads that point on every run from `modelSettings.<model id>.autoCompactWindow` in `~/.claude/settings.json`. Without one, the bar spans the whole window.
- **Peer name.** The directory shows the session's peer name, the name other sessions use to message it with SendMessage (`my-project-3f`). The script reads it from `~/.claude/sessions/<pid>.json`. When the name doesn't start with the directory name, it gets its own line.
- **Time left.** Each reset time is followed by the time left until it, in compact units, e.g. `(2h30m)` or `(3d1h)`.
- **Themes.** Every color comes from a theme: `catppuccin-mocha` (default), `tokyo-night`, `nord`, `gruvbox-dark` or `dracula`. Pick one with `STATUSLINE_THEME`. To compare them, run `bash bin/statusline-themes.sh`. Each theme is one line of 19 hex colors in `set_theme`, one per role.

## Install

The npm package installs the upstream script, not this fork. Clone the fork and run its installer:

```bash
git clone https://github.com/markusressel/claude-statusline.git
node claude-statusline/bin/install.js
```

The installer backs up your old status line, if you have one. It then copies the script to `~/.claude/statusline.sh` and configures your Claude Code settings.

The relative times and pace markers only change when the status line runs again. Without a timer, it only runs on events like a new message, so add `refreshInterval` to the `statusLine` block of `~/.claude/settings.json` to re-run it every minute:

```json
"statusLine": {
  "type": "command",
  "command": "bash \"$HOME/.claude/statusline.sh\"",
  "refreshInterval": 60
}
```

To pick a theme other than the default, set `STATUSLINE_THEME`, or change the `theme=` line near the top of `~/.claude/statusline.sh`.

## Requirements

- [jq](https://jqlang.github.io/jq/) — for parsing JSON
- curl — for fetching rate limit data
- git — for branch info

On macOS:

```bash
brew install jq
```

## Uninstall

```bash
node claude-statusline/bin/install.js --uninstall
```

If you had a previous statusline, it restores it from the backup. Otherwise it removes the script and cleans up your settings.

## License

MIT
