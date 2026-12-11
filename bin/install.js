#!/usr/bin/env node

const fs = require("fs");
const path = require("path");
const os = require("os");
const { execSync } = require("child_process");

const STATUSLINE_SRC = path.resolve(__dirname, "statusline.sh");
const HOME = os.homedir();

// The apps the status line installs into. Each gets its own copy of the script and a
// statusLine block in its settings. An existing statusLine block that points elsewhere is
// kept in statusline.previous.json, so --uninstall can put it back.
const TARGETS = {
  claude: {
    app: "Claude Code",
    dir: path.join(HOME, ".claude"),
    settings: path.join(HOME, ".claude", "settings.json"),
    command: 'bash "$HOME/.claude/statusline.sh"',
    // Claude Code is the default target, installed even when ~/.claude does not exist yet
    present: () => true,
  },
  agy: {
    app: "agy",
    dir: path.join(HOME, ".gemini"),
    // agy (Antigravity CLI) reads its settings from here, not from ~/.gemini/settings.json
    settings: path.join(HOME, ".gemini", "antigravity-cli", "settings.json"),
    command: 'bash "$HOME/.gemini/statusline.sh"',
    present: () => fs.existsSync(path.join(HOME, ".gemini", "antigravity-cli")) || hasCommand("agy"),
  },
};
for (const t of Object.values(TARGETS)) {
  t.dest = path.join(t.dir, "statusline.sh");
  t.previous = path.join(t.dir, "statusline.previous.json");
}

const blue = "\x1b[38;2;0;153;255m";
const green = "\x1b[38;2;0;175;80m";
const red = "\x1b[38;2;255;85;85m";
const yellow = "\x1b[38;2;230;200;0m";
const dim = "\x1b[2m";
const reset = "\x1b[0m";

function log(msg) {
  console.log(`  ${msg}`);
}

function success(msg) {
  console.log(`  ${green}✓${reset} ${msg}`);
}

function warn(msg) {
  console.log(`  ${yellow}!${reset} ${msg}`);
}

function fail(msg) {
  console.error(`  ${red}✗${reset} ${msg}`);
}

function hasCommand(cmd) {
  try {
    execSync(`which ${cmd}`, { stdio: "ignore" });
    return true;
  } catch {
    return false;
  }
}

function checkDeps() {
  return ["jq", "curl", "git"].filter((dep) => !hasCommand(dep));
}

function readSettings(file) {
  if (!fs.existsSync(file)) return {};
  try {
    return JSON.parse(fs.readFileSync(file, "utf-8"));
  } catch {
    fail(`Could not parse ${file} — fix it manually`);
    process.exit(1);
  }
}

function writeSettings(file, settings) {
  fs.writeFileSync(file, JSON.stringify(settings, null, 2) + "\n");
}

// --claude and --agy pick the targets. Without either, install into every app that is
// present: always Claude Code, and agy when it is installed.
function selectTargets() {
  const picked = Object.keys(TARGETS).filter((key) => process.argv.includes(`--${key}`));
  if (picked.length > 0) return picked.map((key) => TARGETS[key]);
  const targets = [];
  for (const t of Object.values(TARGETS)) {
    if (t.present()) targets.push(t);
    else log(`${dim}${t.app} not found — skipping it${reset}`);
  }
  return targets;
}

function uninstallTarget(t) {
  log(`${blue}${t.app}${reset}`);
  const backup = t.dest + ".bak";

  if (fs.existsSync(backup)) {
    fs.copyFileSync(backup, t.dest);
    fs.unlinkSync(backup);
    success(`Restored previous statusline from ${dim}${backup}${reset}`);
  } else if (fs.existsSync(t.dest)) {
    fs.unlinkSync(t.dest);
    success(`Removed ${dim}${t.dest}${reset}`);
  } else {
    warn("No statusline found — nothing to remove");
  }

  if (fs.existsSync(t.settings)) {
    const settings = readSettings(t.settings);
    if (fs.existsSync(t.previous)) {
      settings.statusLine = JSON.parse(fs.readFileSync(t.previous, "utf-8"));
      writeSettings(t.settings, settings);
      fs.unlinkSync(t.previous);
      success(`Restored previous statusLine in ${dim}${t.settings}${reset}`);
    } else if (settings.statusLine) {
      delete settings.statusLine;
      writeSettings(t.settings, settings);
      success(`Removed statusLine from ${dim}${t.settings}${reset}`);
    } else {
      success("Settings already clean");
    }
  }
}

function installTarget(t) {
  log(`${blue}${t.app}${reset}`);
  const settingsDir = path.dirname(t.settings);
  if (!fs.existsSync(settingsDir)) {
    fs.mkdirSync(settingsDir, { recursive: true });
    success(`Created ${settingsDir}`);
  }

  const backup = t.dest + ".bak";
  if (fs.existsSync(t.dest)) {
    fs.copyFileSync(t.dest, backup);
    warn(`Backed up existing statusline to ${dim}${backup}${reset}`);
  }

  fs.copyFileSync(STATUSLINE_SRC, t.dest);
  fs.chmodSync(t.dest, 0o755);
  success(`Installed statusline to ${dim}${t.dest}${reset}`);

  const settings = readSettings(t.settings);
  const old = settings.statusLine;
  if (old && old.type === "command" && old.command === t.command) {
    success("Settings already configured");
    return;
  }
  if (old && !fs.existsSync(t.previous)) {
    fs.writeFileSync(t.previous, JSON.stringify(old, null, 2) + "\n");
    warn(`Saved previous statusLine config to ${dim}${t.previous}${reset}`);
  }
  // Keep the other keys of the block, like refreshInterval or padding
  settings.statusLine = { ...old, type: "command", command: t.command };
  writeSettings(t.settings, settings);
  success(`Updated ${dim}${t.settings}${reset} with statusLine config`);
}

function run() {
  const uninstall = process.argv.includes("--uninstall");
  const title = uninstall ? "Claude Line Uninstaller" : "Claude Line Installer";
  console.log();
  console.log(`  ${blue}${title}${reset}`);
  console.log(`  ${dim}${"─".repeat(title.length)}${reset}`);
  console.log();

  if (!uninstall) {
    const missing = checkDeps();
    if (missing.length > 0) {
      fail(`Missing required dependencies: ${missing.join(", ")}`);
      log(`  Install them and try again.`);
      if (missing.includes("jq")) {
        log(`  ${dim}brew install jq${reset}`);
      }
      process.exit(1);
    }
    success("Dependencies found (jq, curl, git)");
  }

  const targets = selectTargets();
  for (const t of targets) {
    console.log();
    if (uninstall) uninstallTarget(t);
    else installTarget(t);
  }

  const apps = targets.map((t) => t.app).join(" and ");
  console.log();
  if (targets.length === 0) log("Nothing to do.");
  else if (uninstall) log(`${green}Done!${reset} Restart ${apps} to apply changes.`);
  else log(`${green}Done!${reset} Restart ${apps} to see your new status line.`);
  console.log();
}

run();
