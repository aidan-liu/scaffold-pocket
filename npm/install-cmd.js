#!/usr/bin/env node
// ABOUTME: Interactive one-command installer for scaffold-pocket.
// ABOUTME: Builds from source if in a checkout, asks the keyboard layout, installs agent profiles, configures the client.

const { execSync } = require("child_process");
const fs = require("fs");
const os = require("os");
const path = require("path");
const readline = require("readline");

const BIN_DIR = path.join(__dirname, "bin");
const REPO_ROOT = path.dirname(__dirname);

// --- Source Build ---

function isSourceCheckout() {
  return fs.existsSync(path.join(REPO_ROOT, "Package.swift"));
}

function buildFromSource() {
  console.log("  Source checkout detected — building from source...");
  execSync("swift build -c release", { cwd: REPO_ROOT, stdio: "inherit" });

  const releaseBin = path.join(REPO_ROOT, ".build", "release");

  fs.mkdirSync(BIN_DIR, { recursive: true });
  fs.copyFileSync(path.join(releaseBin, "scaffold-pocket"), path.join(BIN_DIR, "scaffold-pocket-native"));
  fs.chmodSync(path.join(BIN_DIR, "scaffold-pocket-native"), 0o755);
}

// --- MCP Client Configuration ---

function ask(question) {
  return new Promise((resolve) => {
    const rl = readline.createInterface({
      input: process.stdin,
      output: process.stdout
    });
    rl.question(question, (answer) => {
      rl.close();
      resolve(answer.trim());
    });
  });
}

async function configureMcpClient() {
  console.log("Configure MCP client");
  console.log("");
  console.log("  1) Claude Code");
  console.log("  2) Cursor");
  console.log("  3) GitHub Copilot (VS Code)");
  console.log("  4) OpenAI Codex");
  console.log("  5) Skip — I'll configure it myself");
  console.log("");

  const choice = await ask("Select your MCP client [1-5]: ");

  switch (choice) {
    case "1":
      configureClaudeCode();
      break;
    case "2":
      configureCursor();
      break;
    case "3":
      configureCopilot();
      break;
    case "4":
      configureCodex();
      break;
    case "5":
      console.log("Skipped. See https://github.com/aidan-liu/scaffold-pocket for manual config.");
      break;
    default:
      console.log("Invalid choice. Skipping client configuration.");
      console.log("See https://github.com/aidan-liu/scaffold-pocket for manual config.");
      break;
  }
}

function configureClaudeCode() {
  // Prefer the claude CLI for safe config merging
  let hasCli = false;
  try {
    execSync("which claude", { stdio: "ignore" });
    hasCli = true;
  } catch (noCli) {
    // claude CLI not in PATH
  }

  if (hasCli) {
    console.log("Adding Scaffold Pocket to Claude Code via CLI...");
    try {
      execSync(
        'claude mcp add --transport stdio scaffold-pocket -- npx -y scaffold-pocket',
        { stdio: "inherit" }
      );
    } catch (addErr) {
      // "already exists" exits non-zero — that's fine
      const msg = addErr.stderr ? addErr.stderr.toString() : "";
      if (!msg.includes("already exists")) {
        console.log("  (server may already be configured)");
      }
    }
    console.log("Claude Code configured.");
    installSkill();
    return;
  }

  console.log("'claude' CLI not found. Updating .mcp.json directly...");
  const written = writeMcpJson(process.cwd(), ".mcp.json", "mcpServers",
    { type: "stdio", command: "npx", args: ["-y", "scaffold-pocket"] }, "Claude Code",
    "claude mcp add --transport stdio scaffold-pocket -- npx -y scaffold-pocket");
  if (written) installSkill();
}

// Adds the Scaffold Pocket server to the JSON config `file` in `dir`, under `rootKey`,
// keeping every other entry. Prints what it did, naming the client `label`;
// on a config it cannot parse it prints `manualHint`, when given, and writes
// nothing. Returns true only when it wrote the entry now.
function writeMcpJson(dir, file, rootKey, entry, label, manualHint) {
  const configPath = path.join(dir, file);
  let config = {};

  if (fs.existsSync(configPath)) {
    try {
      config = JSON.parse(fs.readFileSync(configPath, "utf8"));
    } catch (parseErr) {
      console.error(`Could not parse ${configPath} — add the MCP server manually.`);
      if (manualHint) console.log(`  ${manualHint}`);
      return false;
    }
  }

  if (!config[rootKey]) config[rootKey] = {};

  if (config[rootKey]["scaffold-pocket"]) {
    console.log(`Scaffold Pocket already configured in ${configPath}`);
    return false;
  }

  config[rootKey]["scaffold-pocket"] = entry;

  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(configPath, JSON.stringify(config, null, 2) + "\n");
  console.log(`${label} configured: ${configPath}`);
  return true;
}

// --- Agent Skill ---

// Writes the operating manual (how to drive the iPhone with the Scaffold Pocket tools)
// where Claude Code and Codex load skills: `scaffold-pocket skill --install`.
function installSkill() {
  const nativeBin = path.join(BIN_DIR, "scaffold-pocket-native");
  try {
    execSync(`"${nativeBin}" skill --install`, { stdio: "inherit" });
  } catch (skillErr) {
    console.log("  Could not install the scaffold-pocket skill. Run: npx -y scaffold-pocket skill --install");
  }
}

function configureCursor() {
  writeMcpJson(path.join(process.cwd(), ".cursor"), "mcp.json", "mcpServers",
    { command: "npx", args: ["-y", "scaffold-pocket"] }, "Cursor");
}

function configureCopilot() {
  writeMcpJson(path.join(process.cwd(), ".vscode"), "mcp.json", "servers",
    { type: "stdio", command: "npx", args: ["-y", "scaffold-pocket"] }, "GitHub Copilot");
}

function configureCodex() {
  // Prefer the codex CLI if available
  try {
    execSync("which codex", { stdio: "ignore" });
    console.log("Adding Scaffold Pocket to Codex via CLI...");
    execSync(
      'codex mcp add scaffold-pocket -- npx -y scaffold-pocket',
      { stdio: "inherit" }
    );
    console.log("Codex configured.");
    installSkill();
    return;
  } catch (noCli) {
    // codex CLI not in PATH — fall back to TOML append
  }

  console.log("'codex' CLI not found. Updating ~/.codex/config.toml directly...");
  const codexDir = path.join(process.env.HOME || "", ".codex");
  const configPath = path.join(codexDir, "config.toml");

  if (fs.existsSync(configPath)) {
    const content = fs.readFileSync(configPath, "utf8");
    if (content.includes("[mcp_servers.pocket]")) {
      console.log("Scaffold Pocket already configured in ~/.codex/config.toml");
      return;
    }
  }

  const tomlBlock = [
    "",
    "[mcp_servers.pocket]",
    'command = "npx"',
    'args = ["-y", "scaffold-pocket"]',
    ""
  ].join("\n");

  fs.mkdirSync(codexDir, { recursive: true });
  fs.appendFileSync(configPath, tomlBlock);
  console.log("Codex configured via ~/.codex/config.toml");
  installSkill();
}

// --- Post-install steps (the same ones scaffold-pocket.sh runs) ---

// The keyboard layout question needs a terminal to answer it; without one
// (CI, a piped install) typing stays US QWERTY until `scaffold-pocket configure`.
function configureKeyboard() {
  console.log("Configure keyboard layout");
  if (!process.stdin.isTTY) {
    console.log("  No terminal to answer the keyboard layout question: skipped.");
    console.log("  Typing uses US QWERTY until you run: npx -y scaffold-pocket configure");
    return;
  }
  const nativeBin = path.join(BIN_DIR, "scaffold-pocket-native");
  try {
    execSync(`"${nativeBin}" configure`, { stdio: "inherit" });
  } catch (configureErr) {
    console.log("  Keyboard layout not saved. Run: npx -y scaffold-pocket configure");
  }
}

// Copies the shipped agent profiles to ~/.scaffold-pocket/agents, keeping any
// profile the user already has there.
function installAgentProfiles() {
  console.log("Install agent profiles");
  const source = path.join(__dirname, "agents");
  const dest = path.join(os.homedir(), ".scaffold-pocket", "agents");
  fs.mkdirSync(dest, { recursive: true });
  for (const name of fs.readdirSync(source).filter((f) => f.endsWith(".yaml"))) {
    const target = path.join(dest, name);
    if (fs.existsSync(target)) {
      console.log(`  Skipped (user-customized): ${target}`);
    } else {
      fs.copyFileSync(path.join(source, name), target);
      console.log(`  Installed: ${target}`);
    }
  }
}

// --- Main ---

async function main() {
  console.log("");
  console.log("=== scaffold-pocket installer ===");
  console.log("");

  // Build from source if in a development checkout
  const nativeBin = path.join(BIN_DIR, "scaffold-pocket-native");
  if (!fs.existsSync(nativeBin) && isSourceCheckout()) {
    buildFromSource();
  }

  configureKeyboard();
  installAgentProfiles();
  await configureMcpClient();

  console.log("");
  console.log("Setup complete. Open iPhone Mirroring on your Mac and start using your MCP client.");
  console.log("");
}

main().catch((err) => {
  console.error(err.message || err);
  process.exit(1);
});
