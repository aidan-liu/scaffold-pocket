# Install

Every way to install scaffold-pocket, the per-client setup, and how to update or remove it. An agent setting it up should follow [Onboarding](onboarding.md).

## Requirements

- An Apple Silicon Mac on macOS 15 or later, with Xcode Command Line Tools (`xcode-select --install`)
- An iPhone connected through [iPhone Mirroring](https://support.apple.com/en-us/120421)

## Install

There is no npm or Homebrew package yet: Scaffold Pocket builds from source. Either run the installer, which clones this repository to `~/scaffold-pocket` (or `$SCAFFOLD_POCKET_HOME`) and builds it:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/aidan-liu/scaffold-pocket/main/get-scaffold-pocket.sh)"
```

or clone it yourself:

```bash
git clone https://github.com/aidan-liu/scaffold-pocket.git
cd scaffold-pocket
./scaffold-pocket.sh
```

Both build the release binary, link the `scaffold-pocket` command into `/opt/homebrew/bin` or `/usr/local/bin`, ask for your keyboard layout and install the skill. Then add it to Claude Code as a [plugin](https://docs.claude.com/en/docs/claude-code/plugins):

```
/plugin marketplace add aidan-liu/scaffold-pocket
/plugin install scaffold-pocket@scaffold-pocket
```

or as an MCP Bundle for Claude Desktop: build one from the release binary with `mcpb/build-mcpb.sh .build/release/scaffold-pocket scaffold-pocket.mcpb` (the binary packages itself with `scaffold-pocket bundle-app`) and double-click it. The bundle carries the binary inside a small app, `scaffold-pocket.app`. Claude starts the server as its own process, not as part of Claude, so macOS asks for the permissions for **scaffold-pocket** (Scaffold's icon), not for Claude: turn on "scaffold-pocket" in both panes, then quit and reopen Claude. The bundle is signed ad hoc, so macOS may ask again after you rebuild it.

The first time you take a screenshot, macOS will prompt for **Screen Recording** and **Accessibility** permissions. Grant both. `scaffold-pocket doctor` names the app that needs each grant (the process macOS holds responsible for the server: your terminal or editor, or scaffold-pocket itself when Claude starts it) and links the System Settings pane to open.

Every MCP client receives a short operating manual in the server instructions. For the full version as a skill, run `scaffold-pocket skill --install`; the installer does it for you.

<details>
<summary>Per-client setup</summary>

#### Claude Code

```bash
claude mcp add --transport stdio scaffold-pocket -- scaffold-pocket
```

#### GitHub Copilot (VS Code)

Add to `.vscode/mcp.json`:

```json
{
  "servers": {
    "scaffold-pocket": {
      "type": "stdio",
      "command": "scaffold-pocket"
    }
  }
}
```

#### Cursor

Add to `.cursor/mcp.json` in your project root:

```json
{
  "mcpServers": {
    "scaffold-pocket": {
      "command": "scaffold-pocket"
    }
  }
}
```

#### OpenAI Codex

```bash
codex mcp add scaffold-pocket -- scaffold-pocket
```

Or add to `~/.codex/config.toml`:

```toml
[mcp_servers.scaffold-pocket]
command = "scaffold-pocket"
```

#### Goose

Add to `~/.config/goose/config.yaml`:

```yaml
extensions:
  scaffold-pocket:
    name: scaffold-pocket
    cmd: scaffold-pocket
    enabled: true
    type: stdio
    timeout: 300
```

#### Cline

Open **MCP Servers → Configure → Configure MCP Servers** and add to `cline_mcp_settings.json`:

```json
{
  "mcpServers": {
    "scaffold-pocket": {
      "command": "scaffold-pocket",
      "disabled": false
    }
  }
}
```

</details>

## Updating

`scaffold-pocket update` pulls and rebuilds a source checkout (`--dry-run` prints the command without running it). `status`, `check_health` and `scaffold-pocket doctor` say when a newer release is out on GitHub; `status` and `check_health` ask at most once a day, doctor asks each time it runs, and `updateCheck: false` turns all of it off. By hand:

```bash
# curl installer: run it again
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/aidan-liu/scaffold-pocket/main/get-scaffold-pocket.sh)"

# From a checkout
git pull && ./scaffold-pocket.sh
```

## Uninstall

```bash
./uninstall-scaffold-pocket.sh
```

`uninstall-scaffold-pocket.sh` also stops and removes the [`serve` agent](cli.md#serve) if you installed it. By hand:

```bash
launchctl bootout gui/$(id -u)/tech.scaffold-ai.pocket.serve
rm ~/Library/LaunchAgents/tech.scaffold-ai.pocket.serve.plist ~/.scaffold-pocket/serve-token
rm -r ~/.scaffold-pocket/oauth    # only after public mode
```
