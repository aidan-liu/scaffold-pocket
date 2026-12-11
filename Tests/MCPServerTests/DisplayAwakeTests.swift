/*
 * Copyright 2026 Async-IO.org
 * Modified 2026 by Scaffold LLC for Scaffold Pocket.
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
// ABOUTME: Tests for the display-awake hold: one assertion for overlapping runs, released by the last one, off by setting.
// ABOUTME: A counting fake stands in for IOKit, plus one round trip through the real assertion API.

import Foundation
import os
import XCTest
@testable import scaffold_pocket

/// Counts assertions instead of keeping the test Mac's display awake.
private final class CountingAsserter: DisplayAwakeAsserting, @unchecked Sendable {
    let state = OSAllocatedUnfairLock(initialState: (taken: [String](), released: [UInt32]()))
    var refuses = false

    func assertAwake(reason: String) -> UInt32? {
        if refuses { return nil }
        return state.withLock {
            $0.taken.append(reason)
            return UInt32($0.taken.count)
        }
    }

    func release(_ assertion: UInt32) {
        state.withLock { $0.released.append(assertion) }
    }
}

final class DisplayAwakeTests: XCTestCase {

    func testOverlappingRunsShareOneAssertionReleasedByTheLast() {
        let asserter = CountingAsserter()
        let hold = DisplayAwake(asserter: asserter, enabled: { true })
        hold.enter(reason: "scaffold-pocket test")
        hold.enter(reason: "scaffold-pocket start_recording")
        XCTAssertTrue(hold.isHeld)
        hold.leave()
        XCTAssertTrue(hold.isHeld, "the recording still runs")
        hold.leave()
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(asserter.state.withLock { $0.taken }, ["scaffold-pocket test"])
        XCTAssertEqual(asserter.state.withLock { $0.released }, [1])
        hold.leave()
        XCTAssertEqual(asserter.state.withLock { $0.released }, [1], "an extra leave releases nothing")
    }

    func testDuringHoldsForTheBodyAndReleasesOnAThrow() {
        struct Failure: Error {}
        let asserter = CountingAsserter()
        let hold = DisplayAwake(asserter: asserter, enabled: { true })
        let held = hold.during("scaffold-pocket run_steps") { hold.isHeld }
        XCTAssertTrue(held)
        XCTAssertThrowsError(try hold.during("scaffold-pocket tap") { throw Failure() })
        XCTAssertFalse(hold.isHeld)
        XCTAssertEqual(asserter.state.withLock { $0.released }, [1, 2])
    }

    func testTurnedOffItAssertsNothing() {
        let asserter = CountingAsserter()
        let hold = DisplayAwake(asserter: asserter, enabled: { false })
        hold.during("scaffold-pocket test") {}
        XCTAssertEqual(asserter.state.withLock { $0.taken }, [])
    }

    func testARefusedAssertionIsRetriedByTheNextRun() {
        let asserter = CountingAsserter()
        asserter.refuses = true
        let hold = DisplayAwake(asserter: asserter, enabled: { true })
        hold.during("first") { XCTAssertFalse(hold.isHeld) }
        asserter.refuses = false
        hold.during("second") { XCTAssertTrue(hold.isHeld) }
    }

    /// The real IOKit assertion is taken and released.
    func testTheIOKitAssertionRoundTrips() throws {
        let live = IOPMDisplayAwake()
        let id = try XCTUnwrap(live.assertAwake(reason: "scaffold-pocket unit test"))
        live.release(id)
    }
}
