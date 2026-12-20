/*
 * Copyright 2026 Scaffold LLC.
 *
 * Licensed under the Apache License, Version 2.0 (the "License"); you may not
 * use this file except in compliance with the License. You may obtain a copy of
 * the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS, WITHOUT
 * WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied. See the
 * License for the specific language governing permissions and limitations under
 * the License.
 */
// ABOUTME: The `tape` subcommand: records exact taps, swipes and typing on iPhone Mirroring with their timings, and plays them back.
// ABOUTME: A tape starts on the Home Screen, so its replay presses Home, then repeats each action at the time it was recorded.

import AppKit
import CoreGraphics
import Darwin
import Foundation
import HelperLib

// MARK: - The tape

/// One recorded action, at its time from the start of the recording. Positions
/// are in points, relative to the iPhone Mirroring window, as every input tool takes them.
struct TapeAction: Codable, Equatable {
    enum Kind: String, Codable, Equatable {
        case tap, longPress, swipe, drag, type, key
    }

    let kind: Kind
    /// Milliseconds from the start of the recording to the start of this action.
    let atMs: Int
    var x: Double? = nil
    var y: Double? = nil
    /// Where a swipe or a drag ends.
    var toX: Double? = nil
    var toY: Double? = nil
    /// How long a long press is held, or a swipe or a drag takes.
    var durationMs: Int? = nil
    /// What was typed.
    var text: String? = nil
    /// A key that isn't typed text (return, delete, an arrow), with its modifiers.
    var key: String? = nil
    var modifiers: [String]? = nil
}

/// A whole recording: what to replay, when, and in a window of what size.
struct PocketTape: Codable, Equatable {
    /// The only file version this binary reads and writes.
    static let currentVersion = 1
    /// File suffix of a saved tape.
    static let fileSuffix = ".tape.json"

    let version: Int
    /// The iPhone Mirroring window's size while recording, in points. A replay in a
    /// window of another size scales each position by the same amount.
    let windowWidth: Double
    let windowHeight: Double
    /// From the end of the countdown to the moment the recording stopped.
    let durationMs: Int
    let actions: [TapeAction]

    enum LoadError: LocalizedError, Equatable {
        case unsupportedVersion(Int)
        case noWindowSize

        var errorDescription: String? {
            switch self {
            case .unsupportedVersion(let version):
                return "this tape is version \(version); this Scaffold Pocket plays version \(PocketTape.currentVersion)"
            case .noWindowSize:
                return "this tape doesn't say how big the iPhone Mirroring window was"
            }
        }
    }

    static func load(path: String) throws -> PocketTape {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let tape = try JSONDecoder().decode(PocketTape.self, from: data)
        guard tape.version == currentVersion else { throw LoadError.unsupportedVersion(tape.version) }
        guard tape.windowWidth > 0, tape.windowHeight > 0 else { throw LoadError.noWindowSize }
        return tape
    }

    func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: url, options: .withoutOverwriting)
    }

    /// `action` as it lands in a window `width` x `height` points: every position
    /// scaled from the recorded window's size, timings unchanged.
    func scaled(_ action: TapeAction, width: Double, height: Double) -> TapeAction {
        let sx = width / windowWidth
        let sy = height / windowHeight
        var moved = action
        moved.x = action.x.map { $0 * sx }
        moved.y = action.y.map { $0 * sy }
        moved.toX = action.toX.map { $0 * sx }
        moved.toY = action.toY.map { $0 * sy }
        return moved
    }
}

// MARK: - Recording

/// Watches the iPhone Mirroring window with a passive CGEvent tap (`.listenOnly`)
/// and keeps each tap, long press, swipe, drag and keystroke made in it, with its
/// time. Clicks outside the window, and keys while another app is in front, are
/// never kept.
///
/// Usage: create, call `start()`, run the run loop, call `stop()` for the tape.
final class TapeRecorder {
    /// A swipe is a flick: one that takes longer is kept as a drag, which holds on.
    static let longestSwipeMs = 400
    /// The shortest a replayed swipe or drag takes.
    static let shortestMoveMs = 60

    private let bridge: MirroringBridge
    private let onAction: (TapeAction, Int) -> Void
    private(set) var actions: [TapeAction] = []

    private var started = DispatchTime.now()
    private var windowOrigin: CGPoint = .zero
    private var windowSize: CGSize = .zero
    private var down: (point: CGPoint, timestamp: CGEventTimestamp, atMs: Int)?
    private var typed = ""
    private var typedAtMs = 0

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// `onAction` hears each action as it's kept, with how many there are now.
    init(bridge: MirroringBridge, onAction: @escaping (TapeAction, Int) -> Void = { _, _ in }) {
        self.bridge = bridge
        self.onAction = onAction
    }

    /// Install the event tap; the clock starts now. False when it can't be made,
    /// which means Accessibility isn't allowed.
    func start() -> Bool {
        guard let info = bridge.getWindowInfo() else { return false }
        windowOrigin = info.position
        windowSize = info.size

        let mask: CGEventMask =
            (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.leftMouseUp.rawValue)
            | (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.tapDisabledByTimeout.rawValue)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: tapeEventCallback, userInfo: selfPtr
        ) else { return false }

        eventTap = tap
        runLoopSource = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), runLoopSource, .commonModes)
        started = DispatchTime.now()
        return true
    }

    /// Remove the event tap and return the tape.
    func stop() -> PocketTape {
        flushTyped()
        if let tap = eventTap { CFMachPortInvalidate(tap) }
        if let source = runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes) }
        eventTap = nil
        runLoopSource = nil
        return PocketTape(
            version: PocketTape.currentVersion,
            windowWidth: Double(windowSize.width), windowHeight: Double(windowSize.height),
            durationMs: nowMs(), actions: actions)
    }

    private func nowMs() -> Int {
        Int((DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000)
    }

    /// What a press from `from` to `to`, held `holdMs`, was: a tap or a long press
    /// where it stayed put, else a swipe or (slower) a drag.
    static func gesture(from: CGPoint, to: CGPoint, holdMs: Int, atMs: Int) -> TapeAction {
        let dx = Double(to.x - from.x)
        let dy = Double(to.y - from.y)
        if (dx * dx + dy * dy).squareRoot() < EventClassifier.tapDistanceThreshold {
            if Double(holdMs) / 1000 >= EventClassifier.longPressThreshold {
                return TapeAction(kind: .longPress, atMs: atMs, x: Double(from.x), y: Double(from.y), durationMs: holdMs)
            }
            return TapeAction(kind: .tap, atMs: atMs, x: Double(from.x), y: Double(from.y))
        }
        let took = max(holdMs, shortestMoveMs)
        return TapeAction(
            kind: took <= longestSwipeMs ? .swipe : .drag, atMs: atMs,
            x: Double(from.x), y: Double(from.y), toX: Double(to.x), toY: Double(to.y), durationMs: took)
    }

    // MARK: Events

    func handleEvent(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout {
            if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        if let info = bridge.getWindowInfo() {
            windowOrigin = info.position
            windowSize = info.size
        }
        switch type {
        case .leftMouseDown: mouseDown(event)
        case .leftMouseUp: mouseUp(event)
        case .keyDown: keyDown(event)
        default: break
        }
    }

    private func mouseDown(_ event: CGEvent) {
        guard inside(event.location), mirroringIsOnTop(at: event.location) else { return }
        down = (event.location, event.timestamp, nowMs())
    }

    /// Whether the window under `point` is iPhone Mirroring's, and not another app's
    /// window in front of it (Scaffold's own Stop button, say).
    private func mirroringIsOnTop(at point: CGPoint) -> Bool {
        guard let pid = bridge.getWindowInfo()?.pid,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return true }
        for window in windows {
            guard (window[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds), rect.contains(point) else { continue }
            return (window[kCGWindowOwnerPID as String] as? pid_t) == pid
        }
        return false
    }

    private func mouseUp(_ event: CGEvent) {
        guard let pressed = down else { return }
        down = nil
        flushTyped()
        let holdMs = Int(EventClassifier.holdSeconds(downTimestamp: pressed.timestamp, upTimestamp: event.timestamp) * 1000)
        let up = event.location
        keep(Self.gesture(
            from: CGPoint(x: pressed.point.x - windowOrigin.x, y: pressed.point.y - windowOrigin.y),
            to: CGPoint(x: up.x - windowOrigin.x, y: up.y - windowOrigin.y),
            holdMs: holdMs, atMs: pressed.atMs))
    }

    private func keyDown(_ event: CGEvent) {
        // Keys typed into any other app are never kept.
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == EnvConfig.mirroringBundleID else { return }
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let modifiers = EventClassifier.extractModifiers(event.flags)
        if let name = EventClassifier.specialKeyName(for: keyCode) {
            flushTyped()
            keep(TapeAction(kind: .key, atMs: nowMs(), key: name, modifiers: modifiers))
            return
        }
        if modifiers.contains(where: { $0 != "shift" }) {
            flushTyped()
            keep(TapeAction(kind: .key, atMs: nowMs(), key: character(of: event) ?? "unknown", modifiers: modifiers))
            return
        }
        guard let char = character(of: event) else { return }
        if typed.isEmpty { typedAtMs = nowMs() }
        typed += char
    }

    /// Consecutive characters are typed as one piece of text, at the first one's time.
    private func flushTyped() {
        guard !typed.isEmpty else { return }
        keep(TapeAction(kind: .type, atMs: typedAtMs, text: typed))
        typed = ""
    }

    private func keep(_ action: TapeAction) {
        actions.append(action)
        onAction(action, actions.count)
    }

    private func inside(_ point: CGPoint) -> Bool {
        let x = point.x - windowOrigin.x
        let y = point.y - windowOrigin.y
        return x >= 0 && x <= windowSize.width && y >= 0 && y <= windowSize.height
    }

    private func character(of event: CGEvent) -> String? {
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &chars)
        guard length > 0 else { return nil }
        return String(utf16CodeUnits: chars, count: length)
    }
}

/// The CGEvent tap's C callback: hands each event to the recorder.
private func tapeEventCallback(
    _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    Unmanaged<TapeRecorder>.fromOpaque(userInfo).takeUnretainedValue().handleEvent(type, event)
    return Unmanaged.passUnretained(event)
}

// MARK: - The command

/// What a `tape` command line asks for.
enum TapeConfig: Equatable {
    /// Go to the Home Screen, count down, then record into `out` until SIGINT.
    case record(out: String, countdown: Int)
    /// Go to the Home Screen and replay the tape at `path`.
    case play(path: String)
}

/// Command lines only `tape` refuses, each naming what to change.
enum TapeArgumentError: LocalizedError, Equatable {
    case missingAction
    case unknownAction(String)
    case missingOut
    case outNotATape(String)
    case outExists(String)
    case badCountdown(String)
    case missingTape

    var errorDescription: String? {
        switch self {
        case .missingAction:
            return "say record or play"
        case .unknownAction(let action):
            return "tape \(action) isn't a command: say record or play"
        case .missingOut:
            return "tape record needs --out <file\(PocketTape.fileSuffix)>"
        case .outNotATape(let path):
            return "\(path) must end in \(PocketTape.fileSuffix)"
        case .outExists(let path):
            return "\(path) already exists; a recording never replaces a file"
        case .badCountdown(let value):
            return "--countdown takes 0 to 10 seconds, not \(value)"
        case .missingTape:
            return "tape play needs the tape to play"
        }
    }
}

/// Orchestrates `tape`. Lines on stdout tell a caller (Scaffold for Mac) where
/// a recording is, one JSON object each: preparing, countdown, recording,
/// action, then saved or failed.
///
/// Usage: `scaffold-pocket tape record --out <file.tape.json> [--countdown <seconds>]`
/// or `scaffold-pocket tape play <file.tape.json>`.
enum TapeCommand {

    static let defaultCountdown = 3

    static var usage: String {
        """
        Usage: scaffold-pocket tape record --out <file\(PocketTape.fileSuffix)> [--countdown <seconds>]
               scaffold-pocket tape play <file\(PocketTape.fileSuffix)>

        record goes to the iPhone's Home Screen, counts down (3 seconds unless
        --countdown says otherwise), then keeps every tap, long press, swipe,
        drag and keystroke made in the iPhone Mirroring window, each with its
        time, until it's sent SIGINT (Ctrl+C). It writes one JSON object per line
        to stdout as it goes: preparing, countdown, recording, action, then
        saved or failed.

        play goes to the Home Screen and repeats each action at the time it was
        recorded, scaled to the window's size now.

        Recording needs Accessibility; going to the Home Screen needs Screen
        Recording.
        """
    }

    static func run(arguments: [String]) -> Int32 {
        let config: TapeConfig
        do {
            config = try parseArguments(arguments)
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            return CLIDispatch.usageExitCode
        }
        switch config {
        case .record(let out, let countdown): return record(out: out, countdown: countdown)
        case .play(let path): return play(path: path)
        }
    }

    static func parseArguments(_ args: [String]) throws -> TapeConfig {
        guard let action = args.first else { throw TapeArgumentError.missingAction }
        let rest = Array(args.dropFirst())
        switch action {
        case "record":
            var out: String?
            var countdown = defaultCountdown
            var i = 0
            while i < rest.count {
                switch rest[i] {
                case "--out":
                    out = try CLIArguments.value(after: "--out", in: rest, at: &i)
                case "--countdown":
                    let value = try CLIArguments.value(after: "--countdown", in: rest, at: &i)
                    guard let seconds = Int(value), (0...10).contains(seconds) else {
                        throw TapeArgumentError.badCountdown(value)
                    }
                    countdown = seconds
                default:
                    throw CLIArguments.unrecognized(rest[i], command: "tape record")
                }
                i += 1
            }
            guard let out else { throw TapeArgumentError.missingOut }
            guard out.hasSuffix(PocketTape.fileSuffix) else { throw TapeArgumentError.outNotATape(out) }
            guard !FileManager.default.fileExists(atPath: out) else { throw TapeArgumentError.outExists(out) }
            return .record(out: out, countdown: countdown)
        case "play":
            guard let path = rest.first else { throw TapeArgumentError.missingTape }
            if rest.count > 1 { throw CLIArguments.unrecognized(rest[1], command: "tape play") }
            return .play(path: path)
        default:
            throw TapeArgumentError.unknownAction(action)
        }
    }

    // MARK: Lines for the caller

    private static func say(_ fields: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys]),
              let line = String(data: data, encoding: .utf8) else { return }
        print(line)
        fflush(stdout)
    }

    /// Says why it stopped, in two short sentences for the person; `detail`, the whole
    /// story, goes to stderr instead when there is more to tell.
    private static func fail(_ message: String, detail: String? = nil) -> Int32 {
        say(["state": "failed", "message": message])
        fputs("Error: \(detail ?? message)\n", stderr)
        return 1
    }

    // MARK: Home

    /// Why the Home Screen couldn't be reached: two short sentences for the person, and
    /// the whole reason, which names the next move for an agent.
    struct NotHome {
        let said: String
        let detail: String
    }

    /// Connect, then press Home, so recording and replay start from the same screen.
    private static func toHomeScreen(_ bridge: MirroringBridge) -> (input: InputSimulation, failure: NotHome?) {
        let capture = ScreenCapture(bridge: bridge)
        let describer = ScreenDescriber(
            bridge: bridge, capture: capture, textRecognizer: TargetAssembly.textRecognizer())
        let input = IPhoneMirroringTarget.input(bridge: bridge, pasteVerifier: describer, launchPolicy: nil)
        // The refusal quotes what the window says and names the next move.
        if let refusal = input.ensureConnected(tag: "tape") {
            return (input, NotHome(said: notAccepting(bridge.sessionBlock()?.move, state: bridge.getState()), detail: refusal))
        }
        if case .failed(let reason) = MirroringMenuCommand.pressHome(bridge: bridge, input: input, describer: describer) {
            return (input, NotHome(
                said: "Your iPhone didn't go to its Home Screen. Close whatever is open on it, then try again.",
                detail: "Couldn't go to the Home Screen: \(reason)"))
        }
        return (input, nil)
    }

    /// Why iPhone Mirroring won't take input and what to do, in two sentences: the
    /// block's, else what its window's state calls for.
    static func notAccepting(_ move: SessionBlockMove?, state: WindowState) -> String {
        if let move { return move.forPerson }
        switch state {
        case .notRunning: return "iPhone Mirroring isn't open. Open it and connect your iPhone, then try again."
        case .minimized: return "iPhone Mirroring is minimized. Bring it back from the Dock, then try again."
        case .noWindow: return "iPhone Mirroring has no window open. Open its window, then try again."
        case .paused, .connected: return "Something in the iPhone Mirroring window is in the way. Clear it, then try again."
        }
    }

    // MARK: Record

    private static func record(out: String, countdown: Int) -> Int32 {
        say(["state": "preparing"])
        let bridge = MirroringBridge()
        let (_, failure) = toHomeScreen(bridge)
        if let failure { return fail(failure.said, detail: failure.detail) }
        guard bridge.getWindowInfo() != nil else { return fail("The iPhone Mirroring window isn't open. Open it, then try again.") }
        bridge.activate()

        // 3, 2, 1 on screen over the phone, as well as in Scaffold.
        RunCountdown.show(seconds: countdown, over: bridge.getWindowInfo()) { second in
            say(["state": "countdown", "seconds": second])
        }

        let recorder = TapeRecorder(bridge: bridge) { action, count in
            say(["state": "action", "kind": action.kind.rawValue, "count": count, "atMs": action.atMs])
        }
        guard recorder.start() else {
            return fail("Scaffold can't see your clicks yet. Turn it on in System Settings › Privacy & Security › Accessibility, then try again.")
        }
        say(["state": "recording"])
        // ⌘Q finishes, the same as Scaffold's Stop; the corner badge says so.
        nonisolated(unsafe) let mainLoop = CFRunLoopGetCurrent()
        let finishKey = FinishKey { CFRunLoopStop(mainLoop) }
        let caught = finishKey.start()
        let badge = caught ? HUDPanel.recordingBadge() : nil
        SignalStoppedRunLoop.run(stoppedBy: SIGINT)
        finishKey.stop()
        badge?.orderOut(nil)

        let tape = recorder.stop()
        guard !tape.actions.isEmpty else { return fail("Nothing was recorded. Tap, swipe or type in the iPhone Mirroring window before you stop.") }
        do {
            try tape.write(to: URL(fileURLWithPath: out))
        } catch {
            return fail("The recording couldn't be saved. Try again.", detail: "Couldn't save the recording to \(out): \(error.localizedDescription)")
        }
        say(["state": "saved", "path": out, "actions": tape.actions.count, "durationMs": tape.durationMs])
        return 0
    }

    // MARK: Play

    private static func play(path: String) -> Int32 {
        let tape: PocketTape
        do {
            tape = try PocketTape.load(path: path)
        } catch {
            fputs("Error: can't read the tape \(path): \(error.localizedDescription)\n", stderr)
            return 1
        }
        let bridge = MirroringBridge()
        RunCountdown.show(over: bridge.getWindowInfo())
        let (input, failure) = toHomeScreen(bridge)
        if let failure {
            fputs("Error: \(failure.detail)\n", stderr)
            return 1
        }
        guard let window = bridge.getWindowInfo() else {
            fputs("Error: Can't find the iPhone Mirroring window.\n", stderr)
            return 1
        }
        usleep(EnvConfig.stepSettlingDelayMs * 1000)

        let started = DispatchTime.now()
        for (index, recorded) in tape.actions.enumerated() {
            let due = started + .milliseconds(recorded.atMs)
            let now = DispatchTime.now()
            if due > now { usleep(UInt32(min((due.uptimeNanoseconds - now.uptimeNanoseconds) / 1000, UInt64(UInt32.max)))) }
            let action = tape.scaled(recorded, width: Double(window.size.width), height: Double(window.size.height))
            if let error = perform(action, input: input) {
                fputs("Error: action \(index + 1) of \(tape.actions.count) (\(action.kind.rawValue)) failed: \(error)\n", stderr)
                return 1
            }
        }
        let seconds = Double((DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000) / 1000
        print("Replayed \(tape.actions.count) action\(tape.actions.count == 1 ? "" : "s") in \(String(format: "%.1f", seconds))s.")
        return 0
    }

    /// Do one action; nil when it went through, else why not.
    static func perform(_ action: TapeAction, input: InputProviding) -> String? {
        switch action.kind {
        case .tap:
            guard let x = action.x, let y = action.y else { return "a tap with no position" }
            return input.tap(x: x, y: y, cursorMode: nil)
        case .longPress:
            guard let x = action.x, let y = action.y else { return "a long press with no position" }
            return input.longPress(x: x, y: y, durationMs: action.durationMs ?? 500, cursorMode: nil)
        case .swipe, .drag:
            guard let x = action.x, let y = action.y, let toX = action.toX, let toY = action.toY else {
                return "a \(action.kind.rawValue) with no start or end"
            }
            let ms = action.durationMs ?? TapeRecorder.longestSwipeMs
            return action.kind == .swipe
                ? input.swipe(fromX: x, fromY: y, toX: toX, toY: toY, durationMs: ms, cursorMode: nil)
                : input.drag(fromX: x, fromY: y, toX: toX, toY: toY, durationMs: ms, cursorMode: nil)
        case .type:
            guard let text = action.text, !text.isEmpty else { return nil }
            let typed = input.typeText(text)
            return typed.success ? nil : typed.error ?? "the text wasn't typed"
        case .key:
            guard let key = action.key else { return "a key with no name" }
            let pressed = input.pressKey(keyName: key, modifiers: action.modifiers ?? [])
            return pressed.success ? nil : pressed.error ?? "the key wasn't pressed"
        }
    }
}
