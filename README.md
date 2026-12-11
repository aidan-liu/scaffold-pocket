# Scaffold Pocket

Let Claude use your real iPhone. Scaffold Pocket is an MCP server for macOS that drives your iPhone through iPhone Mirroring: it reads the screen with on-device OCR, taps, types, swipes and opens apps, with the apps already signed in on the phone. Nothing is installed on the iPhone.

What Claude does once can stay: an exploration becomes a skill, and a skill compiles to a replay that runs without a model.

Scaffold Pocket is a product of [Scaffold](https://scaffold-ai.tech), based on [mirroir-mcp](https://github.com/jfarcand/mirroir-mcp) (see [NOTICE](NOTICE)).

## Requirements

- An Apple Silicon Mac on macOS 15 or later, with Xcode Command Line Tools (`xcode-select --install`)
- An iPhone connected through [iPhone Mirroring](https://support.apple.com/en-us/120421)

iPhone Mirroring works only while the iPhone is locked and near the Mac, and the Mac is awake and unlocked. Unlocking the iPhone or locking the Mac stops input. Apple does not offer iPhone Mirroring in the EU.

## Install

There is no npm or Homebrew package yet. Build from source:

```bash
git clone https://github.com/aidan-liu/scaffold-pocket.git
cd scaffold-pocket
./scaffold-pocket.sh
```

`scaffold-pocket.sh` builds the release binary, links the `scaffold-pocket` command into `/opt/homebrew/bin` or `/usr/local/bin`, asks for your keyboard layout and installs the skill that teaches agents how to use it. Then check that everything is in place:

```bash
scaffold-pocket doctor
```

To add it to Claude Code as a plugin:

```text
/plugin marketplace add aidan-liu/scaffold-pocket
/plugin install scaffold-pocket@scaffold-pocket
```

Or add the server directly:

```bash
claude mcp add --transport stdio scaffold-pocket -- scaffold-pocket
```

Other clients: [Install](docs/install.md).

## How it works

```text
Claude ──MCP──▶ Scaffold Pocket ──iPhone Mirroring──▶ your iPhone
                       │
   explore ──▶ SKILL.md ──▶ compile ──▶ replay, no LLM ──▶ CI: pass · fail · DRIFT
```

- **[Tools](docs/tools.md).** Tap, type, swipe, read the screen, listen, and `run_steps` for a sequence in one call.
- **[Skills](docs/skills-and-ci.md#skills).** Markdown steps an agent follows; `generate_skill` writes them by exploring an app.
- **[Compiled replay](docs/compiled-skills.md).** `scaffold-pocket test` replays a skill with no AI in the loop.
- **[pocket-run](docs/pocket-run.md).** One scenario across iPhone, browser and HTTP, with a `DRIFT` verdict.
- **[Live viewer](docs/cli.md#live-viewer).** Watch or drive the phone from a browser page or a VNC client, under the same permissions as an agent.

## Safety

- **Read-only by default.** Only the read-only tools are exposed until you allow more in [`permissions.json`](docs/permissions.md); `blockedApps` refuses to open the apps you list.
- **Passwords stay yours.** Scaffold Pocket never answers the Mac's password or Touch ID prompt, and tells agents never to type a password on the phone.
- **No telemetry.** The only default network call is a daily check of this repository's latest release (`updateCheck: false` turns it off).
- **Kill switch.** Quit iPhone Mirroring, lock the Mac, or run `scaffold-pocket pause`: no further input reaches the phone.

See [Security](docs/security.md), [Privacy](docs/privacy.md) and [SECURITY.md](SECURITY.md).

## Documentation

| | |
|---|---|
| [Install](docs/install.md) | Install paths and per-client setup |
| [Tools](docs/tools.md) | What each tool does, with its parameters |
| [Skills and CI](docs/skills-and-ci.md) | Skills, `generate_skill`, `scaffold-pocket test` |
| [Security](docs/security.md) and [permissions](docs/permissions.md) | What Scaffold Pocket can do, and how to limit it |
| [Troubleshooting](docs/troubleshooting.md) | Debug mode and common issues |

Everything else: [docs/](docs/). Changes: [CHANGELOG.md](CHANGELOG.md).

## License

Apache 2.0. Copyright 2026 Scaffold LLC; based on mirroir-mcp, copyright 2026 Async-IO.org. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
