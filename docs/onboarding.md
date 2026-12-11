# Onboarding: for the agent setting up Scaffold Pocket

This page is written for you, the coding agent a user asked to set up Scaffold Pocket. Follow it in order. The user's hands are needed for exactly three things: approving macOS permissions, connecting iPhone Mirroring, and answering at most two questions. Do everything else yourself, and end with proof that you can read their iPhone. A first errand on the phone is offered after that, and only runs if the user says yes.

## Rules

- **Look before you ask.** Check what this Mac already has before asking the user anything.
- **Ask at most two questions** in the whole setup. Prefer telling the user what you found and what you are about to do.
- **Never change a permission yourself.** macOS privacy grants are the user's to approve: tell them which pane and which app, and wait.
- **Never type a password, PIN or one-time code**, on the Mac or on the iPhone.
- **Never open the iOS Settings app**, and never tap on the iPhone during setup. The proof in step 3 only reads the screen. Step 4 acts on the phone, and only after the user says yes.
- **Never retry in a loop.** When a step needs the user, say what they must do, wait for them to say it is done, then retry once.

## Step 0: what this Mac can do

Run these and read the results:

```bash
sw_vers -productVersion        # macOS version
uname -m                       # arm64 = Apple silicon
pgrep -x "iPhone Mirroring"    # running or not
xcode-select -p                # Command Line Tools installed or not
command -v scaffold-pocket claude
```

Compare with the prerequisites:

| Requirement | Why |
|---|---|
| macOS 15 (Sequoia) or later | iPhone Mirroring ships with macOS 15 |
| A Mac with Apple silicon | Scaffold Pocket is built and tested for Apple silicon |
| iPhone on iOS 18 or later, signed in to the same Apple Account as the Mac | Apple's requirement for iPhone Mirroring |
| Bluetooth and Wi-Fi on, iPhone near the Mac | Mirroring runs over Continuity |
| iPhone Mirroring available in the user's region | Apple does not offer it everywhere, notably not in the European Union ([Apple's page](https://support.apple.com/en-us/120421)) |
| Xcode Command Line Tools (`xcode-select --install`) | Scaffold Pocket builds from source |

If macOS is older than 15 or the Mac does not qualify, stop and tell the user in one sentence that this Mac cannot run iPhone Mirroring, so Scaffold Pocket cannot drive an iPhone from it. Do not continue.

Then tell the user, in one sentence, what you found and what you will do next.

## Step 1: install and register the server

If `command -v scaffold-pocket` found nothing, build and install it (it takes a few minutes; the keyboard layout question it asks counts as one of your two):

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/aidan-liu/scaffold-pocket/main/get-scaffold-pocket.sh)"
```

Then register Scaffold Pocket with Claude Code:

```bash
claude mcp add --transport stdio scaffold-pocket -- scaffold-pocket
```

For Cursor, VS Code and Claude Desktop, use the configuration block for that client in the [Install guide](install.md#install).

Then install the operating manual, which teaches you (and later sessions) how to drive the phone:

```bash
scaffold-pocket skill --install
```

It writes `~/.claude/skills/scaffold-pocket/SKILL.md` (and the same file for Codex and OpenClaw when they are installed). Read it now with `scaffold-pocket skill`.

## Step 2: run doctor

```bash
scaffold-pocket doctor
```

Every line that does not pass names its fix. Handle them in this order:

1. **iPhone Mirroring not running.** Start it in the background: `open -g -a "iPhone Mirroring"`.
2. **Mirroring not connected.** The doctor line quotes what the window says. Relay it: usually the user must lock their iPhone, or click the button the window shows. Wait for them, then run doctor again.
3. **Screen Recording or Accessibility not granted.** The hint names the app to turn on (the terminal, editor or AI client that runs Scaffold Pocket) and the link that opens the pane. Give the user that sentence and link. Screen Recording needs that app to be quit and reopened afterwards: say so, because your own session may end when they do it.
4. **Screen read failed while Screen Recording passes.** The grant has not taken effect yet: the user must quit and reopen the app named in the hint.

Do not move on until doctor reports no failure. A warning about updates is fine.

## Step 3: the proof

When the MCP tools are available in your session (the client may need a restart after `mcp add`; if so, tell the user and stop here), call:

```
describe_screen(omit_screenshot: true)
```

Read back to the user, in one or two sentences, which app is on their iPhone and a few words of what it shows. That is the proof setup worked. Do not tap, type or open anything to produce it.

## Step 4: a first errand, if the user wants one

Setup is finished at step 3. Offer one thing more, once, and take no for an answer:

> Want to see it act? I can open github.com/aidan-liu/scaffold-pocket in Safari on your iPhone and read the page back to you.

Only if the user says yes:

`open_url` and `tap` change the phone, so they stay hidden until [`permissions.json`](permissions.md) allows them. If you do not have them, tell the user, and with their yes write `{"allow": ["open_url", "tap"]}` to `~/.scaffold-pocket/permissions.json` (add to the `allow` list of a file that exists; never replace it). The server reads the file when it starts: ask the user to reconnect Scaffold Pocket in their client, then go on.

1. Call `open_url` with `https://github.com/aidan-liu/scaffold-pocket`. Say what you are doing in one line first.
2. Call `describe_screen(omit_screenshot: true)` and tell the user the headline the page shows. That is the errand: the phone did something they watched.
3. The page has a "Star on GitHub" banner. Ask whether they want you to tap it, and tap it only on a second yes. If GitHub asks to sign in, stop: never type a password or a code. Give them the link instead: `https://github.com/aidan-liu/scaffold-pocket`.
4. Leave Safari as it is and say that setup is done.

If the user says no at any point, stop there. Do not ask again.

## If something does not fit

- The user's Mac is fine but iPhone Mirroring will not connect: point them to [Apple's iPhone Mirroring page](https://support.apple.com/en-us/120421) and to [Troubleshooting](troubleshooting.md).
- The client cannot run MCP servers: say so; Scaffold Pocket needs an MCP client.
