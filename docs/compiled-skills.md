# Compiled Skills

JIT compilation for UI automation. A compiled skill captures coordinates, timing, and scroll sequences during a learning run, so replay needs no AI and no element search beyond one check per step. Replay is never blind: a step that did not do what it says fails. A labeled tap checks its element by OCR before tapping, a tap recorded by coordinates alone must reach the screen it reached when recorded, `wait_for` polls the screen live, `scroll_to` requires its target on screen after the recorded swipes, and assertions re-run their OCR check. Compilation works for a SKILL.md and for a `.yaml` step file named by path.

## The Problem

Each OCR-dependent step pays for a screen capture plus Vision OCR. Through the MCP server that is about 200ms per screen read. Under `scaffold-pocket test` on 2026-10-27, a live screen read on a real device took about 10.8s: ScreenCaptureKit released its completion handler unanswered, and the capture waited out a 10s timeout before falling back to the `screencapture` CLI. A dropped handler now falls back at once, and every run ends with a `capture: sck=N fallback=M` line, so a degraded capture path shows in the output rather than only as slow steps. A 10-step skill touching `tap`, `wait_for`, `scroll_to`, and `assert_visible` makes 10+ screen reads, on top of actual UI interaction time.

For regression suites running dozens of skills, OCR dominates the total runtime. Worse, OCR introduces non-determinism: text recognition confidence varies between runs, and fuzzy matching can find the wrong element if the screen layout shifts slightly.

## The Solution: Compile Once, Replay Forever

Run the skill once against a real device. The compiler observes everything — which element matched, at what coordinates, how long each `wait_for` took, how many scrolls `scroll_to` needed. It saves all of this into a `.compiled.json` file alongside the source skill file.

On subsequent runs, the test runner detects the compiled file and replays the skill using cached data, with no AI. Every step is still checked against the screen: a labeled tap or `scroll_to` makes one OCR read to verify its element, assertions re-run OCR, and `wait_for` and every `passthrough` step run live.

```
Source:     apps/settings/check-about.md
Compiled:   apps/settings/check-about.compiled.json
```

### Two files named `.compiled.json`

Two different artifacts share the `.compiled.json` suffix, and they never stand in for each other:

- **The skill's compiled file** — `check-about.compiled.json` next to a skill, written by `save_compiled`, `scaffold-pocket compile` or `scaffold-pocket test --learn`. It is a speed cache for standalone `scaffold-pocket test`: recorded coordinates, timing and scroll counts, so a replay skips the element search. This page is about that file.
- **The runner's drift baseline** — `<scenario>.compiled.json` next to an `.ios.yaml` in a consumer repo's `.pocket/`. `pocket-run` records it itself on the first passing run of an `ios` block, and compares the screens of later runs against it (screen drift). The runner never replays from it: every `ios` block runs live through `scaffold-pocket test`.

So `save_compiled` with `emit: true` writes the skill's `.compiled.json` next to the skill and a scenario into `.pocket/`, but never a `.compiled.json` into `.pocket/`: that file belongs to the runner.

## How It Works

There are two ways to compile a skill: AI-driven compilation (recommended) and CLI compilation. Both produce identical `.compiled.json` files.

### AI-Driven Compilation (Recommended)

When an AI agent executes a skill via MCP tools, it already has all the data needed for compilation — tap coordinates from `describe_screen`, timing from step execution, scroll counts from `scroll_to`. Two MCP tools let the AI report this data back to the server:

1. **`record_step`** — called after each step with the step index, type, label, and observed data (coordinates, timing, scroll counts). Each call reads the settled screen the step left, which the next step starts from. For a tap with coordinates and no label, that screen is the tap's destination and is stored as the hint's `arrivalFingerprint`; the step is refused when that screen cannot be read, shows fewer than `compiledTapArrivalMinTexts` labels, still matches the screen before the tap (the one read after the previous step, or by `get_skill` for step 0) because the tap changed nothing, or a later step is already recorded (the screen on display is then not the tap's destination)
2. **`save_compiled`** — called after all steps complete, writes the `.compiled.json` file. With `emit: true` it also writes the same walk into a consumer repo as a runnable iOS scenario (see [Emitting the walk into `.pocket/`](#emitting-the-walk-into-pocket))

The first AI execution IS the compilation. No separate learning run needed.

**How it works:**

1. AI calls `get_skill("check-about")` before running step 1 — response includes compilation status, and the server fingerprints the current screen (local OCR) as the screen the skill starts from
2. If `[Not compiled]` or `[Compiled: stale]`, the AI calls `record_step` after each step:
   - **tap** steps: includes `tap_x`, `tap_y`, `match_strategy` from `describe_screen`
   - **assert** steps: includes `elapsed_ms` (approximate time waited)
   - **wait_for** steps: just index, type, and label (they replay live, polling for the element)
   - **scroll_to** steps: includes `scroll_count` and `scroll_direction`
   - **launch**, **type**, **press_key**, **target**, **long_press**, **drag**, etc.: just index, type, and label
   - every step's `label` is its value as the skill writes it (`l+command`, `"Photo" duration: 1500`, `{ kind: ios, app: "Notes" }`): a SKILL.md replays from these. `record_step` records every step, and notes when `scaffold-pocket test` cannot replay one (a tool with no skill step type, such as `press_back`); that skill is then refused by `scaffold-pocket test` with the reason
3. After all steps succeed, AI calls `save_compiled("check-about")`. It refuses a gap in the recorded step indices, and for a SKILL.md a step that could not replay as recorded (a missing value, a drag without both ends, a measure without an action or `until:`), keeping the session so the AI can record those steps again
4. Server builds `CompiledSkill` with the start-screen fingerprint `get_skill` read, writes `.compiled.json` next to the source file (a skill saved without that `get_skill` call gets no fingerprint, never the screen the run ended on)
5. Next `get_skill("check-about")` returns `[Compiled: fresh]` — AI skips compilation

#### Emitting the walk into `.pocket/`

`save_compiled(skill_name, emit: true, output_dir: <repo root>)` also renders the compiled walk as `<output_dir>/.pocket/apps/<app>/scenarios/<skill>.ios.yaml`, declared in `SAMPLE.md` and the `pocket.yaml` plan — the same tree `generate_skill … emit=true` and `scaffold-pocket record` write, through the same formatter and refusals. Without `output_dir` the nearest `.pocket/` above the server's working directory is used; `~/.pocket` is refused.

- The skill must open with `launch:` (after any `target:` / `reset_app:`). Those opening steps name the app; the scenario writes its own `target: { kind: ios }`, `reset_app` and `launch` for it. An opening step that drives another app is refused.
- The walk starts on the screen `record_step` read after the opening, and each later step reaches the screen `record_step` read after it. Those reads give each tap its on-screen label casing and the `wait_for:` on the screen it reaches. A step whose screen was not read is refused by index.
- A step the scenario cannot carry is refused by index, with its reason: a `wait_for` with an explicit timeout, a tap recorded by coordinates alone (no label to replay by), an AI-only step, or a step type the scenario grammar has no verb for.
- A value the skill takes from `${VAR}` is emitted as that placeholder, as it is stored in the compiled file.

The skill's `.compiled.json` is written first. When the emit is refused the result is an error carrying the `Saved …` text, then `emit failed:` and the reason; the compiled file stays written.

The server derives `compiledAction` from the reported data:
- `tap` + coordinates → `.tap` (a labeled tap is checked by OCR finding its element; a tap with no label records `arrivalFingerprint`, the screen it led to, which replay must reach)
- `wait_for` → `.passthrough` (polls the screen live until the element shows or its timeout passes)
- `assert_visible` / `assert_not_visible` → `.assertion` (timed delay **plus** a real re-OCR verification)
- `scroll_to` + count/direction → `.scrollSequence` (replayed swipes)
- `launch`, `type`, `press_key`, etc. → `.passthrough` (run live; these need no OCR)
- `tap` without coordinates, `target`, `long_press`, `drag` → `.passthrough` (run live by the normal executor)

### CLI Compilation (Alternative)

```bash
scaffold-pocket compile apps/settings/check-about
```

The CLI compiler:
1. Resolves and parses the skill (YAML or SKILL.md)
2. Wraps the OCR subsystem in a `RecordingDescriber` that caches every result
3. Fingerprints the screen before the first step runs: the screen the skill starts from
4. Executes each step against the real device, exactly like `scaffold-pocket test`
5. After each step, reads the cached OCR data to build `StepHints`:
   - **tap** → captures exact (x, y) coordinates and match strategy; a tap with no cached match is marked `passthrough`
   - **long_press** → marked as `passthrough` (a compiled tap would replay it as a short tap)
   - **wait_for** → marked as `passthrough` (a recorded delay would pass without looking at the screen; live, it polls until the element shows or its timeout passes)
   - **measure** → marked as `passthrough` (a recorded delay would pass without running its action or its `until` check)
   - **assert_visible** / **assert_not_visible** → compiles to an `assertion` (records the observed delay, then re-runs real OCR verification on replay)
   - **scroll_to** → captures the number of scrolls and where the content was (`down` for further down the page)
   - **drag** → marked as `passthrough` (needs two runtime OCR lookups, so it is not pre-resolved)
   - **launch, type, swipe, press_key, home, shake, open_url, reset_app, set_network, target** → marked as `passthrough` (nothing to pre-resolve; a `type` that pastes still OCR-confirms each paste)
   - **screenshot** → marked as `passthrough` (still captures, useful for verification)
6. Saves the compiled JSON with a SHA-256 hash of the source skill

### Replay

```bash
scaffold-pocket test apps/settings/check-about
```

The test runner auto-detects `check-about.compiled.json` and uses it:

| Compiled Action | What Happens on Replay |
|----------------|----------------------|
| `tap` | A labeled tap reads the screen once. Its element within `compiledTapPositionTolerance` points (per axis) of the recorded spot → `input.tap(x, y)` at the cached coordinates. Found elsewhere → tapped where it is now, and the step message names both positions. Not found → the step **fails** without tapping. A tap recorded by coordinates alone (an icon with no text) has nothing to find before it, so it is checked after: replay reads the screen first and does not tap when it already matches `arrivalFingerprint` (the screen the tap reached when recorded), since then even a dropped tap would look right. Otherwise it taps the cached coordinates and polls until the screen matches `arrivalFingerprint`, up to the `wait_for` timeout, else the step **fails**. Screens are compared on their multi-character structural texts (keyboard letters do not count); a destination with fewer than `compiledTapArrivalMinTexts` of them, or no recorded `arrivalFingerprint`, fails without tapping |
| `assertion` | `usleep(observedDelayMs + sleep buffer)`, then delegates to the normal `StepExecutor` for a real OCR `assert_visible` / `assert_not_visible` check |
| `scroll_sequence` | Replay exact N swipes in the recorded direction, then read the screen: the target visible → pass. Missing → one extra swipe in the same direction and another read; still missing → the step **fails** |
| `passthrough` | Delegate to normal `StepExecutor`, which runs the step live (`wait_for` polls until its element shows or its timeout passes) |

A `tap` or `scroll_sequence` hint paired with a different kind of step (a compiled file that no longer describes its skill) fails that step and asks for a recompile.

The assertion sleep buffer defaults to 200ms but is configurable via `compiledSleepBufferMs` in `EnvConfig`.

To force full OCR and ignore compiled files:

```bash
scaffold-pocket test --no-compiled apps/settings/check-about
```

### Learning from a run

```bash
scaffold-pocket test --learn apps/settings/check-about
```

With `--learn`, `scaffold-pocket test` compiles a skill from its own runs:

- **No fresh compiled file:** the skill runs live. When it passes, its `.compiled.json` is saved next to it with the hints `scaffold-pocket compile` would record from the same run: each labeled tap's coordinates and match strategy, each `scroll_to`'s scroll count and direction, each assertion's delay. A failed run saves nothing.
- **A fresh compiled file:** the skill replays it as above. When the replay fails, the skill runs once more live, from the screen the failed replay left, and when that run passes its compiled file is saved again. When it fails too, the run fails and the old file stays.

Some steps are learned as `passthrough`, so they run live on replay: a tap made on the Home Screen (a live tap goes to the icon above the label, a compiled one would land on the label), and a tap or `scroll_to` made after a `target:` step switched to something other than the iPhone. Nothing is saved for a skill that plays a scene, or for a YAML skill whose compiled file holds the recorded steps of the SKILL.md beside it. A skill that can't be saved still passes; the run says why on stderr.

The learning run makes one extra screen read, of the screen the skill starts from (the file's `screenFingerprint`). A replay is not free of screen reads: each compiled tap still makes one screen read to check its element, as many as a live tap makes, and `wait_for`, assertions and `passthrough` steps read the screen live. What a replay saves is the read after each swipe of a `scroll_to`; a compiled tap goes to its recorded spot when its element is still there, and to where it is now when it moved.

`--learn` is refused with `--dry-run`, and does nothing with `--no-compiled`.

## File Format

```json
{
  "version": 6,
  "source": {
    "sha256": "a1b2c3...",
    "compiledAt": "2026-02-19T14:30:00Z"
  },
  "device": {
    "windowWidth": 410.0,
    "windowHeight": 898.0,
    "orientation": "portrait"
  },
  "steps": [
    {
      "index": 0,
      "type": "launch",
      "label": "Settings",
      "hints": { "compiledAction": "passthrough" }
    },
    {
      "index": 1,
      "type": "tap",
      "label": "General",
      "hints": {
        "compiledAction": "tap",
        "tapX": 205.0,
        "tapY": 340.5,
        "matchStrategy": "exact"
      }
    },
    {
      "index": 2,
      "type": "wait_for",
      "label": "About",
      "hints": { "compiledAction": "passthrough" }
    },
    {
      "index": 3,
      "type": "scroll_to",
      "label": "Model Name",
      "hints": {
        "compiledAction": "scroll_sequence",
        "scrollCount": 3,
        "scrollDirection": "down"
      }
    },
    {
      "index": 4,
      "type": "assert_visible",
      "label": "iPhone",
      "hints": {
        "compiledAction": "assertion",
        "observedDelayMs": 200
      }
    }
  ]
}
```

The optional `screenFingerprint` field (a SHA-256 hash of sorted structural texts plus an icon count) is the screen the skill starts from, read before its first step. Both producers record that same moment: `scaffold-pocket compile` and `get_skill` → `save_compiled`. `scaffold-pocket test` never compares or rewrites it; it is the baseline a caller compares the screen a run starts on against.

A step's `label` is its replay value: the step's value written the way the skill parser reads it back (`General`, `l+command`, `"About" timeout: 30`, `{ from: "A", to: "B" }`), keeping any `${VAR}` placeholder. A SKILL.md's steps are rebuilt from `type` and `label` when `scaffold-pocket test` replays it.

## Staleness Detection

The compiled file is invalidated when any of these change:

| Condition | Result | What Happens |
|-----------|--------|-------------|
| Source skill edited | `stale` | SHA-256 mismatch → warning, falls back to full OCR |
| Window dimensions changed | `stale` | Device mismatch → warning, falls back to full OCR |
| Format version bumped | `stale` | Version mismatch → warning, falls back to full OCR |

Staleness checks return one of two `StalenessResult` values: `fresh` or `stale`. The screen content is not a staleness signal: without `--learn`, `scaffold-pocket test` reads compiled files and never rewrites one, so a run cannot quietly re-bless a changed screen. It then writes a compiled file only to the path `--compiled-out` names — the reference `pocket-run` records for an iOS scenario's drift check on its first green run or in accept mode. With `--learn` it saves a skill's compiled file after a passing live run (see [Learning from a run](#learning-from-a-run)).

When a compiled file is stale, the test runner prints a warning and runs the skill with full OCR. Recompile to update — either by running the skill again via AI (which records the steps again when it sees `[Compiled: stale]`) or via the CLI:

```bash
scaffold-pocket compile apps/settings/check-about
```

A SKILL.md replays its compiled file's steps while that file is fresh, and its `## Replay` block's steps otherwise:

- edited since it was compiled, or compiled by an older format version, it runs the steps of its `## Replay` block live, and `scaffold-pocket compile <name>` recompiles it from them; with no block it is **refused**: run it again through an MCP client;
- a window-size change still falls back to full OCR, replaying the recorded steps live.

## Where Compiled Files Live

Compiled `.json` files live alongside their source skill files. For skills in the [mirroir-skills](https://github.com/jfarcand/mirroir-skills) repository:

```
mirroir-skills/
  skills/
    apps/
      settings/
        check-about.md                ← source SKILL.md (committed)
        check-about.compiled.json     ← compiled on your machine (not committed)
      clock/
        set-timer.md
        set-timer.compiled.json
```

The mirroir-skills repository commits no compiled files: every user compiles against their own device. In your own skill directories, committing or ignoring them is your choice.

Compiled files are device-specific (coordinates depend on window dimensions). If your team uses different display modes or device models, each device configuration needs its own compilation run.

## What Cannot Be Compiled

AI-only steps (`remember`, `verify`, `summarize`, and a `condition` or `repeat` written as free text or as a block) need an AI to interpret them and cannot be compiled. They are recorded with `hints: null`. `scaffold-pocket test` has no AI client, so it reports each one as `NOT EVALUATED` (`not evaluated: <step> needs an AI client`) and the skill fails, live or compiled; the steps after it still run.

## Architecture

### AI-Driven Compilation (via MCP tools)

```
AI executes skill steps via MCP tools
  ↓
After each step → AI calls record_step(index, type, label, coords/timing)
  ↓
Server accumulates CompiledStep[] in CompilationSession (thread-safe)
  ↓
After all steps → AI calls save_compiled(skill_name)
  ↓
Server builds CompiledSkill, writes .compiled.json next to source
  ↓  (emit: true) CompiledWalkBuilder → PocketAppTreeEmitter → .pocket/apps/<app>/
scaffold-pocket test can now replay without AI, verifying each step
```

### CLI Compilation (via scaffold-pocket compile)

```
┌─────────────────────────────────────────────────┐
│  scaffold-pocket compile                                │
│                                                 │
│  SkillFileLoader ─→ StepExecutor ─→ BuildHints│
│                       ↑                    ↓    │
│              RecordingDescriber      CompiledJSON│
│              (caches OCR results)                │
└─────────────────────────────────────────────────┘
```

### Replay (both paths produce identical output)

```
┌─────────────────────────────────────────────────┐
│  scaffold-pocket test (with compiled)                   │
│                                                 │
│  CompiledStepExecutor                           │
│    tap        → OCR check, then input.tap(x, y) │
│    assertion  → usleep + StepExecutor (re-OCR)  │
│    scroll_seq → N × input.swipe + OCR check     │
│    passthrough→ StepExecutor (live, wait_for)   │
│                                                 │
│  Zero AI. A step the screen does not show fails.│
└─────────────────────────────────────────────────┘
```

### Key Source Files

| File | Purpose |
|------|---------|
| `Sources/scaffold-pocket/CompilationTools.swift` | MCP tools `record_step` + `save_compiled` (schemas; `record_step` hint derivation) |
| `Sources/scaffold-pocket/SaveCompiledHandler.swift` | `save_compiled` logic: writes the `.compiled.json`, and with `emit: true` the `.pocket/` scenario |
| `Sources/scaffold-pocket/CompiledWalkBuilder.swift` | Turns the recorded steps and the screen read after each into the walk the `.pocket/` emitter renders |
| `Sources/scaffold-pocket/CompilationSession.swift` | `CompilationSession`: recorded steps and the start-screen fingerprint `get_skill` reads |
| `Sources/scaffold-pocket/CompiledSkill.swift` | Data model: `CompiledSkill`, `CompiledStep`, `StepHints`, file I/O, SHA-256 |
| `Sources/scaffold-pocket/RecordingDescriber.swift` | Decorator that caches OCR results during CLI compilation |
| `Sources/scaffold-pocket/CompileCommand.swift` | CLI `compile` subcommand orchestration |
| `Sources/scaffold-pocket/SkillFileLoader.swift` | Loads a skill for `test`/`compile`: a SKILL.md from its fresh `.compiled.json`, else its `## Replay` block (`SkillMdReplay`); a `.yaml` file from its steps |
| `Sources/scaffold-pocket/CompiledStepExecutor.swift` | Replays compiled steps from their hints, verifying each on the live screen |
| `Tests/MCPServerTests/CompilationToolsTests.swift` | AI-driven compilation session, hint derivation, I/O tests |
| `Tests/TestRunnerTests/CompiledSkillTests.swift` | JSON round-trip, staleness, path derivation tests |
| `Tests/TestRunnerTests/CompiledStepExecutorTests.swift` | Coordinate-only tap, assertion, scroll, passthrough tests |
| `Tests/TestRunnerTests/CompiledReplayVerificationTests.swift` | Replay verification: labeled tap at spot / moved / absent, live `wait_for`, `scroll_to` target check |

## Design Rationale

**Why JSON for compiled output?** Compiled skills are machine-generated, machine-consumed. No human writes them. No AI reads them. JSON gives type-safe `Codable` round-trips with zero parsing ambiguity, numeric precision for coordinates, and schema enforcement on decode.

**Why a companion file, not inline annotations?** The source skill stays clean and readable. Compiled data is a build artifact, not source. Keeping them separate means you can gitignore compiled files if you prefer, or commit them for reproducible CI runs.

**Why two compilation paths?** AI-driven compilation eliminates a separate learning run — the first AI execution of a skill IS the compilation. The CLI path (`scaffold-pocket compile`) exists for environments where AI is unavailable or when you want to compile without an MCP client. A SKILL.md's body is prose for an AI, so the CLI runners (`scaffold-pocket test` and `scaffold-pocket compile`) take a SKILL.md's steps from its fresh `.compiled.json`, rebuilding each from its recorded type and label, else from its `## Replay` block. That makes `record_step`'s `label` the step's value (the app to launch, the text to type, the key to press). A SKILL.md with neither is refused, naming the missing block.

**Why does `scaffold-pocket test` never rewrite a compiled file?** A test run that re-recorded its own baseline whenever the screen changed would accept every change it was meant to catch, and the change would never reach the report or the exit code. Hard staleness (`stale`) means the source skill, window dimensions, or format version changed — the cached coordinates are no longer trustworthy and the safe move is a full-OCR run. Recompiling is an explicit act: `scaffold-pocket compile`, or an AI that records the steps again when `get_skill` answers `[Compiled: stale]`.

**Why a configurable assertion sleep buffer (default 200ms) instead of adaptive?** Simplicity. The buffer covers minor timing variance between runs and defaults to 200ms, overridable via `compiledSleepBufferMs`. If a particular step needs more time, edit the YAML to add an explicit `wait_for` before the sensitive step and recompile: a `wait_for` polls live, so it waits exactly as long as the screen needs.

**Why does replay still read the screen?** A replay that taps recorded coordinates and sleeps recorded delays passes whether or not the app did anything: a moved button, a slow screen, or a different page all pass silently. One OCR read per labeled tap and per `scroll_to` is the price of a step that fails when the screen does not show what it says. Compiled replay still saves the search: no AI, no scrolling hunt, and no waiting longer than the screen needs.
