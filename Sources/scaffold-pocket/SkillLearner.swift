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
// ABOUTME: `scaffold-pocket test --learn`: saves a passing live run of a skill as its compiled file.
// ABOUTME: Each step keeps the hint `scaffold-pocket compile` would record, read from the run's own screen reads.

import Foundation

/// The compiled file a live run of one skill earns under `--learn`. Before each
/// step the executor's describer is wrapped in a `RecordingDescriber` (a `target:`
/// step swaps in a new one), so after the step the element a tap matched and the
/// scrolls a `scroll_to` took become its hint, the way `scaffold-pocket compile`
/// records them. No screen read is added but one of the start screen, recorded
/// as the compiled file's `screenFingerprint`.
final class SkillLearner {
    private let bridge: any WindowBridging
    private var hints: [Int: StepHints] = [:]
    private var startScreen: ScreenFingerprint?
    private var readsBeforeStep = 0
    private var stepStart: CFAbsoluteTime = 0

    /// `bridge` is the iPhone Mirroring window the compiled file records.
    init(bridge: any WindowBridging) {
        self.bridge = bridge
    }

    /// Start learning a skill on `executor`: forget the last one and read the
    /// screen it starts from.
    func begin(_ executor: StepExecutor) {
        hints = [:]
        startScreen = CompileCommand.screenFingerprint(describer: executor.describer)
    }

    /// Called just before a step runs on `executor`.
    func willRun(_ executor: StepExecutor) {
        readsBeforeStep = Self.recording(executor).callCount
        stepStart = CFAbsoluteTimeGetCurrent()
    }

    /// Called just after step `index` ran on `executor`.
    func didRun(_ index: Int, step: SkillStep, result: StepResult, executor: StepExecutor) {
        guard result.status == .passed else { return }
        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - stepStart) * 1000)
        // A compiled tap or scroll replays on the iPhone, so only one made there is kept.
        let onPhone = executor.profile.name == IPhoneMirroringTarget.profile.name
        switch step {
        case .tap:
            guard onPhone, let describer = executor.describer as? RecordingDescriber,
                  describer.callCount > readsBeforeStep, let screen = describer.lastResult else {
                hints[index] = .passthrough()
                return
            }
            // On the Home Screen a live tap goes to the icon above its label, which a
            // compiled tap at the label would miss: it stays live.
            let height = Double(bridge.getWindowInfo()?.size.height ?? 0)
            if SpotlightDetector.isHomeScreenVisible(elements: screen.elements, windowHeight: height) {
                hints[index] = .passthrough()
                return
            }
            if let hint = CompileCommand.buildHints(
                step: step, result: result, describer: describer, elapsedMs: elapsedMs) {
                hints[index] = hint
            }
        case .scrollTo where !onPhone:
            hints[index] = .passthrough()
        default:
            if let hint = CompileCommand.buildHints(
                step: step, result: result, describer: Self.recording(executor),
                elapsedMs: elapsedMs) {
                hints[index] = hint
            }
        }
    }

    /// The executor's describer as a `RecordingDescriber`, wrapping it first when it
    /// is not one. The wrapper only forwards and remembers the last read.
    private static func recording(_ executor: StepExecutor) -> RecordingDescriber {
        if let recording = executor.describer as? RecordingDescriber { return recording }
        let recording = RecordingDescriber(wrapping: executor.describer)
        executor.switchSubsystems(
            bridge: executor.bridge, input: executor.input, describer: recording,
            ocrDescriber: executor.ocrDescriber, capture: executor.capture,
            profile: executor.profile)
        return recording
    }

    /// Save the passing run `result` of `skill` next to it, for the next run to
    /// replay. A skill that can't be saved leaves the run passed and says why.
    func save(_ skill: SkillDefinition, result: ConsoleReporter.SkillResult) {
        let outputPath = CompiledSkillIO.compiledPath(for: skill.filePath)
        do {
            let compiled = try compiledSkill(skill, result: result)
            try CompiledSkillIO.save(compiled, toPath: outputPath)
            let replayed = compiled.steps.filter {
                $0.hints != nil && $0.hints?.compiledAction != .passthrough
            }.count
            fputs("\nLearn: saved \(skill.name) to \(outputPath) (\(replayed) of "
                + "\(compiled.steps.count) steps from recorded hints); the next run replays it.\n",
                  stderr)
        } catch {
            fputs("\nLearn: nothing saved for \(skill.name): \(error.localizedDescription)\n", stderr)
        }
    }

    /// The compiled skill for the passing run `result` of `skill`.
    func compiledSkill(_ skill: SkillDefinition,
                       result: ConsoleReporter.SkillResult,
                       compiledAt: Date = Date()) throws -> CompiledSkill {
        guard !skill.holdsScene else { throw SkillLearnerError.holdsScene }
        guard result.passed else { throw SkillLearnerError.runFailed }
        if let owner = CompiledSkillIO.skillMdTwinOwningCompiledFile(for: skill.filePath) {
            throw SkillLearnerError.twinOwnsCompiledFile(owner: owner)
        }
        guard let device = CompileCommand.deviceInfo(of: bridge) else {
            throw SkillLearnerError.noWindow
        }
        let labelSteps = CompileCommand.labelSteps(for: skill)
        let steps = skill.steps.indices.map { index in
            CompiledStep(index: index, type: skill.steps[index].typeKey,
                         label: CompileCommand.compiledLabel(labelSteps[index]),
                         hints: hints[index])
        }
        return CompiledSkill(
            version: CompiledSkill.currentVersion,
            source: SourceInfo(
                sha256: try CompiledSkillIO.sha256(of: skill.filePath),
                compiledAt: ISO8601DateFormatter().string(from: compiledAt)),
            device: device,
            steps: steps,
            screenFingerprint: startScreen)
    }
}

/// Why `--learn` saved no compiled file for a skill.
enum SkillLearnerError: LocalizedError, Equatable {
    case runFailed
    case holdsScene
    case noWindow
    case twinOwnsCompiledFile(owner: String)

    var errorDescription: String? {
        switch self {
        case .runFailed:
            return "the run did not pass"
        case .holdsScene:
            return "it plays a scene, a model loop that is never compiled"
        case .noWindow:
            return "the iPhone Mirroring window could not be read"
        case .twinOwnsCompiledFile(let owner):
            return "its compiled file holds the recorded steps of \(owner), which it would overwrite"
        }
    }
}
