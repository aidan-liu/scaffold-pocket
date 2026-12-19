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
// ABOUTME: Tests the window command's arguments and the JSON it prints.
// ABOUTME: Moving a real window needs iPhone Mirroring and Accessibility, so these stop at the command line.

import CoreGraphics
import XCTest
@testable import scaffold_pocket

final class WindowCommandTests: XCTestCase {

    func testNoOptionsOnlyReadsTheFrame() throws {
        XCTAssertEqual(try WindowCommand.parseArguments([]), WindowCommandOptions())
    }

    func testMoveTakesAPointAndRaiseIsAFlag() throws {
        let options = try WindowCommand.parseArguments(["--move", "1200,80", "--raise", "--stage"])
        XCTAssertEqual(options.move, CGPoint(x: 1200, y: 80))
        XCTAssertTrue(options.raise)
        XCTAssertTrue(options.stage)
    }

    func testMoveTakesAPointLeftOfOrAboveTheMainDisplay() throws {
        XCTAssertEqual(try WindowCommand.parseArguments(["--move", "-1440,-30"]).move, CGPoint(x: -1440, y: -30))
        XCTAssertEqual(try WindowCommand.parseArguments(["--move", "12.5, 40"]).move, CGPoint(x: 12.5, y: 40))
    }

    func testRefusesAMoveWithoutTwoNumbers() {
        XCTAssertThrowsError(try WindowCommand.parseArguments(["--move"])) {
            XCTAssertEqual($0 as? CLIArgumentError, .missingValue(flag: "--move"))
        }
        for bad in ["1200", "1200,80,4", "a,b", "1200,", ",80", "nan,80"] {
            XCTAssertThrowsError(try WindowCommand.parseArguments(["--move", bad]), bad) {
                XCTAssertEqual($0 as? CLIArgumentError,
                               .invalidValue(flag: "--move", value: bad, expected: "x,y in points, such as 1200,80"))
            }
        }
    }

    func testRefusesAnythingElse() {
        XCTAssertThrowsError(try WindowCommand.parseArguments(["--size", "10,10"])) {
            XCTAssertEqual($0 as? CLIArgumentError, .unknownOption("--size", command: "window"))
        }
        XCTAssertThrowsError(try WindowCommand.parseArguments(["left"])) {
            XCTAssertEqual($0 as? CLIArgumentError, .unexpectedArgument("left", command: "window"))
        }
    }

    func testPrintsTheFrameInWholePoints() {
        XCTAssertEqual(WindowCommand.json(CGRect(x: 1200.4, y: 79.6, width: 354, height: 781)),
                       "{\"x\":1200,\"y\":80,\"width\":354,\"height\":781}")
        XCTAssertEqual(WindowCommand.json(CGRect(x: -1440, y: 0, width: 354, height: 781)),
                       "{\"x\":-1440,\"y\":0,\"width\":354,\"height\":781}")
    }
}
