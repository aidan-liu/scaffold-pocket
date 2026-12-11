# Privacy Policy

Effective December 11, 2026. This policy covers scaffold-pocket and the Scaffold Pocket plugin, published by Scaffold LLC.

Scaffold Pocket runs on your Mac. The publisher runs no server for it, has no accounts, and receives none of your data; Scaffold Pocket itself collects no analytics.

## What Scaffold Pocket reads

When your AI client calls its tools, Scaffold Pocket takes screenshots of the iPhone Mirroring window and reads the text in them on your Mac. That can include personal data: names, messages, email addresses, or anything else your phone is showing. `read_clipboard` copies text on the phone and reads it from your Mac's clipboard, where Universal Clipboard brings it; the text goes to your AI client like any other tool reply and is never written to a log.

## Where your data goes

- **To your AI client.** Screenshots and screen text go to the MCP client that called the tool, such as Claude Code. That client's own terms and privacy policy decide what happens next, including what it sends to its AI provider.
- **To an AI provider you set up, only if you set one up.** Some features, such as playing a game from screenshots, can call a provider you configure, such as Anthropic or OpenAI, and send it screenshots and screen text. That provider's terms and privacy policy apply. These features stay off until you configure them.
- **To GitHub, without your screen data.** At most once a day, and each time you run `scaffold-pocket doctor`, Scaffold Pocket asks `api.github.com` for this project's latest release. Like any web request, this reveals your IP address to GitHub. Turn it off with `updateCheck: false` in the settings.
- **To the addresses you choose.** If you set `yoloModelURL`, Scaffold Pocket downloads a model from it. The installer clones this project from GitHub. Neither download sends your screen data.

## What Scaffold Pocket stores on your Mac

These stay on your Mac until you delete them:

- settings, permissions, the update-check result and any models, in `~/.scaffold-pocket`
- an activity log, one file per day in `~/.scaffold-pocket/activity/`, kept 14 days: each tool call's time, tool, argument names, outcome and duration. It never holds what was typed, a URL, a point or anything read off the screen. Turn it off with `"activityLog": false` in `settings.json`
- a debug log, at `~/.scaffold-pocket/debug.log` (and the previous one at `~/.scaffold-pocket/debug.log.1` once it passed 10 MB)
- skills you generate or save, which can contain text read from your screen
- screen recordings you start, in the file the tool reports

Scaffold Pocket does not sync or upload any of them. To remove them, delete the files and `~/.scaffold-pocket`.

## Your controls

- Only read-only tools are available until you allow more in `permissions.json`. See [Permissions](permissions.md).
- `blockedApps` stops `launch_app` from opening the apps you name.
- `scaffold-pocket pause` stops all input while the session stays connected; `scaffold-pocket resume` lets it through again.
- Quitting iPhone Mirroring, unlocking the iPhone, locking the Mac's screen, or quitting your MCP client stops all input and capture; an app you quit is never reopened for the agent.

Scaffold Pocket is not intended for users under 18.

## Contact

Ask questions or report a concern through [GitHub Issues](https://github.com/aidan-liu/scaffold-pocket/issues) or at support@scaffold-ai.tech. Changes to this policy appear in this file's [history](https://github.com/aidan-liu/scaffold-pocket/commits/main/docs/privacy.md).
