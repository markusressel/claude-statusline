# claude-statusline

[![Claude Code](https://img.shields.io/badge/Claude_Code-supported-D97757?logo=claude&logoColor=white)](https://claude.com/claude-code)
[![CI](https://github.com/markusressel/claude-statusline/actions/workflows/ci.yml/badge.svg)](https://github.com/markusressel/claude-statusline/actions/workflows/ci.yml)
[![agy](https://img.shields.io/badge/agy-supported-8E75B2?logo=googlegemini&logoColor=white)](https://antigravity.google/)

Configure the status line of Claude Code and agy (Antigravity CLI) to show limits, directory and git info

A fork of [nilbuild/claude-statusline](https://github.com/nilbuild/claude-statusline) with meter bars, pace markers, themes and agy support.

![demo](./.github/demo.png)

## What this fork changes

- **Meter bars.** Each rate-limit row is a flat braille meter with half-cell steps. The whole fill has one color for its state: ok, warn, serious, critical.
- **Pace markers.** The `current` (5-hour) and `weekly` rows draw a `│` where usage would be if you spent evenly through the window. Usage up to the marker is dim. Usage past it is drawn in an overage color, and the row shows how far over you are, e.g. `10+`. Below pace, the stretch up to the marker is dim green, to show your headroom.
- **Context bar.** A `context` row shows the tokens in the context window against the auto-compact point. The script reads that point on every run from `modelSettings.<model id>.autoCompactWindow` in `~/.claude/settings.json`. Without one, the bar spans the whole window.
- **Peer name** (Claude Code only). The directory shows the session's peer name, the name other sessions use to message it with SendMessage (`my-project-3f`). The script reads it from `~/.claude/sessions/<pid>.json`. When the name doesn't start with the directory name, it gets its own line. Claude Code replaces the name with a generated title while the session runs, so the session's PID is shown after it (`#12345`). The PID stays the same until the session ends, and `messagingSocketPath` in the same file gives the address for SendMessage (`uds:<path>`).
- **Time left.** Each reset time is followed by the time left until it, in compact units, e.g. `(2h30m)` or `(3d1h)`.
- **Themes.** Every color comes from a theme: `catppuccin-mocha` (default), `tokyo-night`, `nord`, `gruvbox-dark` or `dracula`. Pick one with `STATUSLINE_THEME`. To compare them, run `bash bin/statusline-themes.sh`. Each theme is one line of 19 hex colors in `set_theme`, one per role.
- **agy.** The same script is also the status line of agy, with the same rows and themes. See [agy](#agy-antigravity-cli).

## Install

The npm package installs the upstream script, not this fork. Clone the fork and run its installer:

```bash
git clone https://github.com/markusressel/claude-statusline.git
node claude-statusline/bin/install.js
```

The installer sets up Claude Code, and agy too when it finds it (see [agy](#agy-antigravity-cli)). To set up only one of them, pass `--claude` or `--agy`.

For Claude Code, the installer backs up your old `~/.claude/statusline.sh` to `statusline.sh.bak`, if you have one, and copies the script there. It then points the `statusLine` block of `~/.claude/settings.json` at it. The other keys of that block, like `refreshInterval`, stay. If the block ran another command, it is saved to `~/.claude/statusline.previous.json` first. Running the installer again updates the script the same way.

The relative times and pace markers only change when the status line runs again. Without a timer, it only runs on events like a new message, so add `refreshInterval` to the `statusLine` block of `~/.claude/settings.json` to re-run it every minute:

```json
"statusLine": {
  "type": "command",
  "command": "bash \"$HOME/.claude/statusline.sh\"",
  "refreshInterval": 60
}
```

The usage numbers that Claude Code passes to the script are those of the session's last response, so in an idle session they get old. The script therefore asks the usage API at most once a minute, for all sessions together, and shows that answer in every session. If the API hasn't answered for three minutes, it shows the numbers from Claude Code.

To pick a theme other than the default, set `STATUSLINE_THEME`, or change the `theme=` line near the top of the installed script (`~/.claude/statusline.sh`, or `~/.gemini/statusline.sh` for agy). The installer overwrites that line when you run it again.

## agy (Antigravity CLI)

The same script works as the status line of [agy](https://antigravity.google/). It sees agy's input by its `"product": "antigravity"` field and shows the same rows:

- the model, without the effort suffix agy adds to its name, and the effort in its own slot
- the directory, branch and the age of the conversation
- the context bar over the whole context window (agy has no auto-compact setting to read)
- the `current` (5-hour) and `weekly` rows from agy's quota buckets, with pace markers. agy sends the quota only on some runs, so the script keeps the last buckets in `/tmp/claude/`. Accounts without a 5-hour limit only get the `weekly` row.

It never reads Claude credentials or calls the Anthropic API when it runs in agy. The installer sets agy up when `~/.gemini/antigravity-cli` exists or `agy` is on the `PATH`. `--agy` sets up only agy:

```bash
node claude-statusline/bin/install.js --agy
```

For agy, the installer works like for Claude Code, with other paths: it copies the script to `~/.gemini/statusline.sh` (old one to `statusline.sh.bak`) and points `statusLine` in `~/.gemini/antigravity-cli/settings.json` at it. If that block ran another command, it is saved to `~/.gemini/statusline.previous.json`, and `--uninstall` puts it back.

agy has no `refreshInterval`, and no other way to re-run the status line on a timer. It runs it on its own events only, like typing or agent output. While agy is idle, the time left and the pace markers don't change; the reset times themselves stay right.

## List the running sessions

`bin/claude-sessions.sh` lists the Claude Code sessions running on this machine: PID, status, name, directory, branch, model, effort, context size and age. The model, effort and context size are those of the session's last response. Pass SSH host names to list the sessions of other machines instead. They need `jq`, but not this repository:

```bash
bash bin/claude-sessions.sh          # this machine
bash bin/claude-sessions.sh laptop   # over SSH
```

## Requirements

- [jq](https://jqlang.github.io/jq/) — for parsing JSON
- curl — for fetching Claude rate limit data when Claude Code doesn't send it
- git — for branch info

On macOS:

```bash
brew install jq
```

## Uninstall

```bash
node claude-statusline/bin/install.js --uninstall
```

Like the installer, it handles Claude Code and agy, or only the one you name with `--claude` or `--agy`.

For each app, it puts back the old script from `statusline.sh.bak`, or removes the script if there is no backup. It then puts back the `statusLine` block from `statusline.previous.json`, or removes the block if there is none.

## Development

```bash
bash tests/render.sh      # snapshot tests of the status line
bash tests/install.sh     # installer tests in temporary HOMEs
```

`tests/render.sh` renders each payload in `tests/render/*.json` with a fixed clock and compares the output with the `.out` file next to it. After an intended change to the output, run `bash tests/render.sh --update` and check the diff of the `.out` files. CI runs both scripts and shellcheck on Linux and macOS (with its bash 3.2) for every pull request.

## License

MIT
