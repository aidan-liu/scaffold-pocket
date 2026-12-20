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
// ABOUTME: Tests `scaffold-pocket test --learn`'s SkillLearner: a passing live run becomes a compiled
// ABOUTME: skill holding the tap it matched, after a `target:` step too, and a failed run saves nothing.

import XCTest
import HelperLib
@testable import scaffold_pocket

final class SkillLearnerTests: XCTestCase {

    private var tmpDir = ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        tmpDir = NSTemporaryDirectory() + "skill-learner-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: tmpDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: tmpDir)
        super.tearDown()
    }

    private func load(_ name: String, _ content: String) throws -> SkillDefinition {
        let path = tmpDir + "/" + name
        try content.write(toFile: path, atomically: true, encoding: .utf8)
        return try SkillFileLoader.load(filePath: path)
    }

    /// Run `skill` on a fresh Clock walk with a learner, as `--learn` runs it live.
    private func learn(_ skill: SkillDefinition) -> (SkillLearner, ConsoleReporter.SkillResult) {
        let phone = ClockWalkDouble()
        let executor = phone.executor()
        let learner = SkillLearner(bridge: phone.bridge)
        learner.begin(executor)
        let result = TestRunner.executeSkill(
            skill: skill, executor: executor, verbose: false, learner: learner)
        return (learner, result)
    }

    /// The walk opens with a `target:` step, which swaps the executor's describer:
    /// the tap after it is still learned with the spot its element was found at.
    func testAPassingRunKeepsTheTapItMatched() throws {
        let skill = try load("walk.yaml", ClockWalkDouble.skillYAML)
        let (learner, result) = learn(skill)
        XCTAssertTrue(result.passed, result.failureReasons.joined(separator: "\n"))

        let compiled = try learner.compiledSkill(skill, result: result)

        XCTAssertEqual(compiled.steps.map(\.index), [0, 1, 2, 3])
        XCTAssertEqual(compiled.steps.map { $0.hints?.compiledAction },
                       [.passthrough, .passthrough, .tap, .passthrough])
        // "World Clock" is the sixth row of the Alarms screen the tap was made on.
        XCTAssertEqual(compiled.steps[2].hints?.tapX, 200)
        XCTAssertEqual(compiled.steps[2].hints?.tapY, 370)
        XCTAssertEqual(compiled.steps[2].label, "World Clock")
        XCTAssertEqual(compiled.source.sha256, try CompiledSkillIO.sha256(of: skill.filePath))
        XCTAssertNotNil(compiled.screenFingerprint)
    }

    /// The learned file is fresh for the skill, so the next run replays it.
    func testTheSavedFileIsFreshForTheNextRun() throws {
        let skill = try load("walk.yaml", ClockWalkDouble.skillYAML)
        let (learner, result) = learn(skill)
        learner.save(skill, result: result)

        let window = try XCTUnwrap(StubBridge().getWindowInfo())
        let fresh = TestRunner.freshCompiledSkills(
            for: [skill], windowWidth: Double(window.size.width),
            windowHeight: Double(window.size.height), warn: { _ in })
        XCTAssertEqual(fresh[skill.filePath]?.steps.count, 4)
    }

    func testAFailedRunIsNotLearned() throws {
        let yaml = "name: Miss\nsteps:\n  - launch: \"Clock\"\n  - tap: \"Bedtime\"\n"
        let skill = try load("miss.yaml", yaml)
        let (learner, result) = learn(skill)
        XCTAssertFalse(result.passed)

        XCTAssertThrowsError(try learner.compiledSkill(skill, result: result)) {
            XCTAssertEqual($0 as? SkillLearnerError, .runFailed)
        }
        learner.save(skill, result: result)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: CompiledSkillIO.compiledPath(for: skill.filePath)))
    }
}
