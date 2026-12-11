# Scaffold Pocket

Let Claude use your real iPhone through macOS iPhone Mirroring, then replay what it did without an LLM. Claude reads the screen with on-device OCR, taps, swipes, types and opens apps. The phone stays stock: no Developer Mode, no Xcode, no jailbreak, and nothing to install on it.

## Install

Build the `scaffold-pocket` command first ([Install](https://github.com/aidan-liu/scaffold-pocket#install)), then add the plugin:

```
/plugin marketplace add aidan-liu/scaffold-pocket
/plugin install scaffold-pocket@scaffold-pocket
```

## Requirements

- An Apple Silicon Mac on macOS 15 or later, with an iPhone connected through [iPhone Mirroring](https://support.apple.com/en-us/120421)
- The `scaffold-pocket` command on your PATH, because the plugin starts the server with it
- Screen Recording and Accessibility permissions for the app that runs the server; macOS asks on first use

## Allow it to act on the phone

The server fails closed. Until you allow more, Claude only gets read-only tools such as `describe_screen`, `screenshot` and `status`. To let it act, create `~/.scaffold-pocket/permissions.json`:

```json
{
  "allow": ["tap", "swipe", "type_text", "launch_app"],
  "blockedApps": ["Your Bank"]
}
```

Once tools that act are allowed, Claude can tap and type in any app you have not blocked, including messages and payments. Claude is told to ask you before sending, buying, deleting or changing a setting. The kill switch is quitting iPhone Mirroring, unlocking the iPhone, locking the Mac's screen, or quitting Claude; an app you quit is never reopened for the agent. See [Permissions](https://github.com/aidan-liu/scaffold-pocket/blob/main/docs/permissions.md) and [Security](https://github.com/aidan-liu/scaffold-pocket/blob/main/docs/security.md).

## What it runs, sends and fetches

- **Runs:** `scaffold-pocket`, the command you built. It starts one local process that talks to Claude over stdin and stdout and opens no network port.
- **Update check:** at most once a day it asks GitHub (`api.github.com`) for this project's newest release. Turn this off with `updateCheck: false` in the settings.
- **Sends to Claude:** screenshots and screen text you ask it to read. These can show whatever is on your phone, so close anything you would not share.
- **Optional, off until you configure it:** some features, such as playing a game from screenshots, can call an AI provider you set up, such as Anthropic or OpenAI, and send it screenshots and screen text. An element-detection model is downloaded only from a URL you set.
- **Stores:** settings, skills, the update-check result and any models in `~/.scaffold-pocket`. There are no accounts and no analytics.

## Learn more

[Documentation](https://github.com/aidan-liu/scaffold-pocket) · [Issues](https://github.com/aidan-liu/scaffold-pocket/issues) · [Privacy](https://github.com/aidan-liu/scaffold-pocket/blob/main/docs/privacy.md)

Licensed under Apache-2.0. Scaffold Pocket is based on [mirroir-mcp](https://github.com/jfarcand/mirroir-mcp) by Async-IO.org; see NOTICE.
