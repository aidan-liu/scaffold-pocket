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
// ABOUTME: Tests that a remote caller's output_dir must already hold a .pocket/ tree.
// ABOUTME: Runs against a real temporary directory; nothing is mocked.

import XCTest
@testable import scaffold_pocket

final class PocketRootRemoteTests: XCTestCase {

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketRootRemoteTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testARemoteOutputDirWithoutATreeIsRefused() {
        let refusal = PocketRootLocator.remoteRefusal(explicitDir: directory.path, transport: .http)
        XCTAssertTrue(refusal?.contains("existing .pocket/") == true, refusal ?? "nil")
    }

    func testARemoteOutputDirHoldingATreeIsAllowed() throws {
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent(PocketRootLocator.dirName), withIntermediateDirectories: true)
        XCTAssertNil(PocketRootLocator.remoteRefusal(explicitDir: directory.path, transport: .http))
    }

    func testATreeThatIsAFileIsRefused() throws {
        try Data().write(to: directory.appendingPathComponent(PocketRootLocator.dirName))
        XCTAssertNotNil(PocketRootLocator.remoteRefusal(explicitDir: directory.path, transport: .http))
    }

    func testStdioAndNoOutputDirAreNotChecked() {
        XCTAssertNil(PocketRootLocator.remoteRefusal(explicitDir: directory.path, transport: .stdio))
        XCTAssertNil(PocketRootLocator.remoteRefusal(explicitDir: nil, transport: .http))
    }
}
