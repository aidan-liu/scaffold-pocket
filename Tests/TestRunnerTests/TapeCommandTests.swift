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
// ABOUTME: Tests `tape`: its command lines, how a press is sorted into a gesture, the tape file, scaling and replay.

import CoreGraphics
import XCTest
import HelperLib
@testable import scaffold_pocket

final class TapeCommandTests: XCTestCase {

    private func assertRefused(_ args: [String], _ expected: TapeArgumentError,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try TapeCommand.parseArguments(args), file: file, line: line) { error in
            XCTAssertEqual(error as? TapeArgumentError, expected, file: file, line: line)
        }
    }

    // MARK: Command lines

    func testRecordTakesAnOutAndACountdown() throws {
        let out = NSTemporaryDirectory() + "tape-\(UUID().uuidString).tape.json"
        XCTAssertEqual(try TapeCommand.parseArguments(["record", "--out", out]), .record(out: out, countdown: 3))
        XCTAssertEqual(try TapeCommand.parseArguments(["record", "--out", out, "--countdown", "0"]),
                       .record(out: out, countdown: 0))
    }

    func testRecordRefusesWhatItCantDo() throws {
        assertRefused([], .missingAction)
        assertRefused(["rewind"], .unknownAction("rewind"))
        assertRefused(["record"], .missingOut)
        assertRefused(["record", "--out", "walk.json"], .outNotATape("walk.json"))
        assertRefused(["record", "--out", "a.tape.json", "--countdown", "11"], .badCountdown("11"))
        assertRefused(["record", "--out", "a.tape.json", "--countdown", "soon"], .badCountdown("soon"))

        let existing = NSTemporaryDirectory() + "tape-\(UUID().uuidString).tape.json"
        FileManager.default.createFile(atPath: existing, contents: Data("{}".utf8))
        defer { try? FileManager.default.removeItem(atPath: existing) }
        assertRefused(["record", "--out", existing], .outExists(existing))

        XCTAssertThrowsError(try TapeCommand.parseArguments(["record", "--out", "a.tape.json", "--loud"]))
    }

    func testPlayTakesOneTape() throws {
        XCTAssertEqual(try TapeCommand.parseArguments(["play", "a.tape.json"]), .play(path: "a.tape.json"))
        assertRefused(["play"], .missingTape)
        XCTAssertThrowsError(try TapeCommand.parseArguments(["play", "a.tape.json", "b.tape.json"]))
    }

    // MARK: Gestures

    func testAPressThatStaysPutIsATapOrALongPress() {
        let tap = TapeRecorder.gesture(from: CGPoint(x: 100, y: 200), to: CGPoint(x: 101, y: 200), holdMs: 90, atMs: 1200)
        XCTAssertEqual(tap, TapeAction(kind: .tap, atMs: 1200, x: 100, y: 200))

        let held = Int(EventClassifier.longPressThreshold * 1000) + 100
        let long = TapeRecorder.gesture(from: CGPoint(x: 50, y: 60), to: CGPoint(x: 50, y: 60), holdMs: held, atMs: 0)
        XCTAssertEqual(long, TapeAction(kind: .longPress, atMs: 0, x: 50, y: 60, durationMs: held))
    }

    func testAPressThatMovesIsASwipeOrADragWithBothEnds() {
        let swipe = TapeRecorder.gesture(from: CGPoint(x: 160, y: 600), to: CGPoint(x: 160, y: 200), holdMs: 180, atMs: 500)
        XCTAssertEqual(swipe, TapeAction(kind: .swipe, atMs: 500, x: 160, y: 600, toX: 160, toY: 200, durationMs: 180))

        let drag = TapeRecorder.gesture(from: CGPoint(x: 40, y: 300), to: CGPoint(x: 280, y: 300), holdMs: 1100, atMs: 900)
        XCTAssertEqual(drag, TapeAction(kind: .drag, atMs: 900, x: 40, y: 300, toX: 280, toY: 300, durationMs: 1100))

        let flick = TapeRecorder.gesture(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 0, y: 300), holdMs: 5, atMs: 0)
        XCTAssertEqual(flick.durationMs, TapeRecorder.shortestMoveMs)
    }

    // MARK: The tape

    private let tape = PocketTape(
        version: PocketTape.currentVersion, windowWidth: 320, windowHeight: 690, durationMs: 4000,
        actions: [
            TapeAction(kind: .tap, atMs: 0, x: 160, y: 345),
            TapeAction(kind: .swipe, atMs: 400, x: 160, y: 600, toX: 160, toY: 200, durationMs: 200),
            TapeAction(kind: .drag, atMs: 900, x: 40, y: 300, toX: 280, toY: 300, durationMs: 700),
            TapeAction(kind: .longPress, atMs: 1800, x: 30, y: 40, durationMs: 800),
            TapeAction(kind: .type, atMs: 2700, text: "hello"),
            TapeAction(kind: .key, atMs: 3500, key: "return", modifiers: []),
        ])

    func testATapeIsWrittenOnceAndReadBack() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory() + "tape-\(UUID().uuidString)/walk.tape.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try tape.write(to: url)
        XCTAssertEqual(try PocketTape.load(path: url.path), tape)
        XCTAssertThrowsError(try tape.write(to: url), "a tape never replaces a file")
    }

    func testATapeOfAnotherVersionOrNoWindowIsRefused() throws {
        let dir = NSTemporaryDirectory() + "tape-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }

        let future = dir + "/future.tape.json"
        try Data(#"{"version":2,"windowWidth":320,"windowHeight":690,"durationMs":0,"actions":[]}"#.utf8)
            .write(to: URL(fileURLWithPath: future))
        XCTAssertThrowsError(try PocketTape.load(path: future)) { error in
            XCTAssertEqual(error as? PocketTape.LoadError, .unsupportedVersion(2))
        }

        let noWindow = dir + "/flat.tape.json"
        try Data(#"{"version":1,"windowWidth":0,"windowHeight":690,"durationMs":0,"actions":[]}"#.utf8)
            .write(to: URL(fileURLWithPath: noWindow))
        XCTAssertThrowsError(try PocketTape.load(path: noWindow)) { error in
            XCTAssertEqual(error as? PocketTape.LoadError, .noWindowSize)
        }
    }

    func testPositionsScaleToTheWindowAndTimingsStay() {
        let moved = tape.scaled(tape.actions[1], width: 480, height: 1035)
        XCTAssertEqual(moved.x, 240)
        XCTAssertEqual(moved.y, 900)
        XCTAssertEqual(moved.toX, 240)
        XCTAssertEqual(moved.toY, 300)
        XCTAssertEqual(moved.atMs, 400)
        XCTAssertEqual(moved.durationMs, 200)
        XCTAssertNil(tape.scaled(tape.actions[4], width: 480, height: 1035).x)
    }

    // MARK: What the person is told

    /// Two sentences: what's wrong, then what to do.
    private func assertTwoSentences(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(text.hasSuffix("."), text, file: file, line: line)
        XCTAssertEqual(text.components(separatedBy: ". ").count, 2, text, file: file, line: line)
        XCTAssertFalse(text.contains("agent"), text, file: file, line: line)
    }

    func testEveryBlockIsTwoSentencesForThePerson() {
        for move in SessionBlockMove.allCases { assertTwoSentences(move.forPerson) }
        XCTAssertEqual(TapeCommand.notAccepting(.lockIPhone, state: .paused),
                       "iPhone Mirroring connects only while your iPhone is locked. Lock it with its side button, then try again.")
        for state in [WindowState.connected, .paused, .notRunning, .noWindow, .minimized] {
            assertTwoSentences(TapeCommand.notAccepting(nil, state: state))
        }
        XCTAssertEqual(TapeCommand.notAccepting(nil, state: .notRunning),
                       "iPhone Mirroring isn't open. Open it and connect your iPhone, then try again.")
    }

    // MARK: Replay

    func testEachActionGoesToTheMatchingInput() {
        let input = StubInput()
        for action in tape.actions {
            XCTAssertNil(TapeCommand.perform(action, input: input), "\(action.kind)")
        }
        XCTAssertEqual(input.tapCalls.map { [$0.x, $0.y] }, [[160, 345]])
        XCTAssertEqual(input.swipeCalls.map { [$0.fromX, $0.fromY, $0.toX, $0.toY] }, [[160, 600, 160, 200]])
        XCTAssertEqual(input.dragCalls.map { [$0.fromX, $0.fromY, $0.toX, $0.toY] }, [[40, 300, 280, 300]])
        XCTAssertEqual(input.pressKeyCalls, ["return"])
    }

    func testAFailedActionSaysWhy() {
        let input = StubInput()
        input.tapResult = "the window is gone"
        XCTAssertEqual(TapeCommand.perform(tape.actions[0], input: input), "the window is gone")
        input.typeTextResult = TypeResult(success: false, error: "no text field")
        XCTAssertEqual(TapeCommand.perform(tape.actions[4], input: input), "no text field")
        XCTAssertNotNil(TapeCommand.perform(TapeAction(kind: .tap, atMs: 0), input: input))
    }
}
