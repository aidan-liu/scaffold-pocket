# Changelog

## 0.1.0 (unreleased)

The first version of Scaffold Pocket, forked from
[mirroir-mcp](https://github.com/jfarcand/mirroir-mcp) 0.55.0 (commit 0b6e3de).
mirroir-mcp's own history is in its repository.

- Renamed the program to `scaffold-pocket`: the command, the MCP server name,
  the Swift module, the settings folder (`~/.scaffold-pocket`), the project
  folder (`.pocket/`), the environment variables (`SCAFFOLD_POCKET_*`), the
  LaunchAgent and bundle identifiers (`tech.scaffold-ai.pocket.*`) and the
  replayer (`pocket-run`). The short `mirroir` alias is gone.
- Replaced the logo, the app icon and the approval pages' colours and footer
  with Scaffold's.
- The update check asks GitHub for this repository's latest release instead
  of the npm registry. There is no npm or Homebrew package yet: install from
  source with `scaffold-pocket.sh` or `get-scaffold-pocket.sh`.
- The Claude Code plugin starts the installed `scaffold-pocket` command, and
  this repository is its marketplace.
- Removed the upstream website, the contributor licence agreement, the Hermes
  and OpenClaw plugins, the MCP registry files and the release, website and
  register workflows.
- Added `scaffold-pocket window`, which prints the iPhone Mirroring window's
  frame and can move it, bring it forward or add it to the active app's Stage
  Manager stage first, so Scaffold for Mac can keep
  it beside its own window while a Pocket automation runs.
- `test`, `compile`, `record` and `tape` hold the phone while they run: another
  of them refuses to start, and servers refuse input to the phone, until it's
  free. A Pocket automation's run and an agent no longer tap over each other.
- With `windowInput` on `auto`, swipes go as HID input: on macOS 26.7 a swipe
  posted to the window was accepted and nothing scrolled, so `scroll_to` gave
  up early. Taps and keys still go to the window.
- Added `scaffold-pocket test --learn`: a skill with no fresh `.compiled.json`
  that passes live gets one saved next to it, with the tap coordinates and
  scroll counts `compile` would record, and later runs replay it. A replay
  that fails runs once more live and is saved again when that passes. Each
  compiled tap still reads the screen once to check its element.
- `test` and `tape play` count down 3, 2, 1 over the iPhone Mirroring window
  before the first step, in a panel that takes no clicks or focus.
  `SCAFFOLD_POCKET_COUNTDOWN` sets the seconds (0 to 10, 0 turns it off).
- `tape record` shows its 3-2-1 on screen over the phone, then a
  "Recording · ⌘Q to finish" badge in the screen's corner. ⌘Q finishes the
  recording, the same as Ctrl+C, and is kept from iPhone Mirroring so it
  doesn't quit. `test` and `tape play` show the same on-screen countdown
  (`SCAFFOLD_POCKET_COUNTDOWN`, 0 to 10 seconds, default 3).
