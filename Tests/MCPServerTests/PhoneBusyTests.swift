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
// ABOUTME: Tests the busy file that keeps a second driver off the phone while a run, test, compile or recording drives it.
// ABOUTME: A live holder refuses others; a dead holder's file and this process's own file hold nothing.

import Darwin
import XCTest
@testable import scaffold_pocket

final class PhoneBusyTests: XCTestCase {

    private var path = ""

    override func setUp() {
        path = NSTemporaryDirectory() + "busy-\(UUID().uuidString).json"
    }

    override func tearDown() {
        unlink(path)
    }

    private func write(pid: Int32) throws {
        let holder = PhoneBusy.Holder(pid: pid, what: "a Pocket automation or skill test", since: "2026-12-19T22:30:00Z")
        try JSONEncoder().encode(holder).write(to: URL(fileURLWithPath: path))
    }

    func testTakesAFreePhoneAndGivesItBack() {
        XCTAssertNil(PhoneBusy.acquire("a skill compile", at: path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: path))
        XCTAssertNil(PhoneBusy.otherHolder(at: path), "its own hold is not another's")
        PhoneBusy.release(at: path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    func testALiveHolderKeepsOthersOff() throws {
        try write(pid: getppid())
        XCTAssertEqual(PhoneBusy.acquire("a recording", at: path)?.pid, getppid())
        XCTAssertEqual(PhoneBusy.during("a recording", at: path) { XCTFail("ran while busy"); return 0 }, 1)
        PhoneBusy.release(at: path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: path), "only the holder gives the phone back")
    }

    func testAScreenRunOnTheMacKeepsPocketOff() throws {
        let screen = NSTemporaryDirectory() + "screen-busy-\(UUID().uuidString).json"
        defer { unlink(screen) }
        let holder = PhoneBusy.Holder(pid: getppid(), what: "a Desktop automation's screen steps", since: "2026-12-19T22:30:00Z")
        try JSONEncoder().encode(holder).write(to: URL(fileURLWithPath: screen))
        XCTAssertEqual(PhoneBusy.screenHolder(at: screen)?.onMac, true)
        XCTAssertEqual(PhoneBusy.during("a recording", at: path, screenPath: screen) { XCTFail("ran while the Mac was busy"); return 0 }, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path), "it never took the phone")
        let line = PhoneBusy.refusal(tool: "tap", holder: PhoneBusy.screenHolder(at: screen)) ?? ""
        XCTAssertTrue(line.hasPrefix("This Mac's pointer and keyboard are busy with a Desktop automation's screen steps"), line)
        unlink(screen)
        XCTAssertNil(PhoneBusy.screenHolder(at: screen))
        XCTAssertEqual(PhoneBusy.during("a recording", at: path, screenPath: screen) { 0 }, 0)
    }

    func testADeadHoldersFileHoldsNothing() throws {
        try write(pid: 999_999)
        XCTAssertNil(PhoneBusy.otherHolder(at: path, alive: { _ in false }))
        XCTAssertEqual(PhoneBusy.during("a skill compile", at: path) { 0 }, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: path))
    }

    func testRefusesInputButNotReadsOrLiftingAFinger() {
        let holder = PhoneBusy.Holder(pid: 42, what: "a Pocket automation or skill test", since: "now")
        XCTAssertNotNil(PhoneBusy.refusal(tool: "tap", holder: holder))
        XCTAssertNil(PhoneBusy.refusal(tool: "describe_screen", holder: holder))
        XCTAssertNil(PhoneBusy.refusal(tool: "touch", arguments: ["action": .string("end")], holder: holder))
        XCTAssertNil(PhoneBusy.refusal(tool: "tap", holder: nil))
    }
}
