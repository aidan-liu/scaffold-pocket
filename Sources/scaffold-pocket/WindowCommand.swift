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
// ABOUTME: The `window` subcommand: prints the iPhone Mirroring window's frame, and moves it or brings it forward first.
// ABOUTME: Scaffold for Mac uses it to put iPhone Mirroring beside its own window while a Pocket automation runs.

import AppKit
import ApplicationServices
import Foundation
import HelperLib

/// What a `window` command line asks for.
struct WindowCommandOptions: Equatable {
    /// Where the window's top-left corner goes, in screen points; nil leaves it where it is.
    var move: CGPoint?
    /// Bring iPhone Mirroring in front of other apps' windows.
    var raise = false
    /// With Stage Manager on, add iPhone Mirroring to the front app's stage.
    var stage = false
}

/// The window server's ID for an Accessibility window. Private, but what window
/// managers have used for years; it needs only Accessibility.
@_silgen_name("_AXUIElementGetWindow")
private func axWindowID(_ element: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// `scaffold-pocket window [--move <x>,<y>] [--raise] [--stage]`.
///
/// A window that is fully covered stops being drawn, and then no frame of the
/// phone can be read, so an app that runs Pocket automations keeps the window
/// in view with this command.
enum WindowCommand {

    static let commandName = "window"
    static let moveOption = "--move"
    static let raiseOption = "--raise"
    static let stageOption = "--stage"
    /// Stage Manager's process, whose strip holds the apps that aren't on stage.
    static let windowManagerBundleID = "com.apple.WindowManager"

    static var usage: String {
        """
        Usage: scaffold-pocket \(commandName) [\(moveOption) <x>,<y>] [\(raiseOption)] [\(stageOption)]

        Prints the iPhone Mirroring window's frame as one line of JSON, in points
        from the top-left corner of the main display:
        {"x":1200,"y":80,"width":354,"height":781}

        Options:
          \(moveOption) <x>,<y>  Move the window so its top-left corner is at x,y first
          \(raiseOption)         Bring iPhone Mirroring in front of other apps' windows first
                          (it becomes the active app)
          \(stageOption)         With Stage Manager on, add iPhone Mirroring to the active
                          app's stage first, so the two show together

        Reading and moving the window need Accessibility for the app that runs
        scaffold-pocket. Exits 1 when iPhone Mirroring isn't running, has no window,
        or the move was refused.
        """
    }

    /// The options of a `window` command line.
    ///
    /// - Throws: `CLIArgumentError` for an unknown argument, or a `--move` without
    ///   two numbers.
    static func parseArguments(_ args: [String]) throws -> WindowCommandOptions {
        var options = WindowCommandOptions()
        var index = 0
        while index < args.count {
            switch args[index] {
            case moveOption:
                // Not CLIArguments.value(after:): a point left of the main display starts with "-".
                index += 1
                guard index < args.count, !args[index].isEmpty else {
                    throw CLIArgumentError.missingValue(flag: moveOption)
                }
                guard let target = point(args[index]) else {
                    throw CLIArgumentError.invalidValue(
                        flag: moveOption, value: args[index], expected: "x,y in points, such as 1200,80")
                }
                options.move = target
            case raiseOption:
                options.raise = true
            case stageOption:
                options.stage = true
            default:
                throw CLIArguments.unrecognized(args[index], command: commandName)
            }
            index += 1
        }
        return options
    }

    /// `x,y` as a point. Either number may be negative: a display can sit left of
    /// or above the main one.
    static func point(_ raw: String) -> CGPoint? {
        let parts = raw.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2,
              let x = Double(parts[0].trimmingCharacters(in: .whitespaces)),
              let y = Double(parts[1].trimmingCharacters(in: .whitespaces)),
              x.isFinite, y.isFinite
        else { return nil }
        return CGPoint(x: x, y: y)
    }

    /// A frame as the line of JSON the command prints, in whole points.
    static func json(_ frame: CGRect) -> String {
        func whole(_ value: CGFloat) -> Int { Int(value.rounded()) }
        return "{\"x\":\(whole(frame.minX)),\"y\":\(whole(frame.minY)),"
            + "\"width\":\(whole(frame.width)),\"height\":\(whole(frame.height))}"
    }

    /// Adds `window` to the active app's stage by pressing its item in Stage
    /// Manager's strip, as dragging it onto the stage would. Does nothing when
    /// Stage Manager is off or the window is already on stage: it has no item then.
    static func addToStage(_ window: AXUIElement) {
        var id: CGWindowID = 0
        guard axWindowID(window, &id) == .success, id != 0,
              let manager = RunningAppLocator.byBundleID(windowManagerBundleID),
              let item = stripItem(showing: id, in: AXUIElementCreateApplication(manager.processIdentifier), depth: 0)
        else { return }
        AXUIElementPerformAction(item, "AXAddToStage" as CFString)
    }

    /// The strip item whose `AXWindowsIDs` holds `id`, searched a few levels down.
    private static func stripItem(showing id: CGWindowID, in element: AXUIElement, depth: Int) -> AXUIElement? {
        var ids: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, "AXWindowsIDs" as CFString, &ids) == .success,
           let numbers = ids as? [NSNumber], numbers.contains(where: { $0.uint32Value == id }) {
            return element
        }
        guard depth < 5 else { return nil }
        for child in LiveMirroringProbe.children(of: element) {
            if let found = stripItem(showing: id, in: child, depth: depth + 1) { return found }
        }
        return nil
    }

    /// Moves or raises the window as asked, then prints its frame. Returns 0, 1
    /// when the window can't be found, read or moved, or the usage exit code.
    static func run(arguments: [String]) -> Int32 {
        let options: WindowCommandOptions
        do {
            options = try parseArguments(arguments)
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            return CLIDispatch.usageExitCode
        }
        guard AXIsProcessTrusted() else {
            fputs("Error: Accessibility is off for the app that runs scaffold-pocket, so the iPhone "
                + "Mirroring window can't be read or moved. Turn it on in System Settings > Privacy & "
                + "Security > Accessibility.\n", stderr)
            return 1
        }
        guard let app = RunningAppLocator.byBundleID(EnvConfig.mirroringBundleID) else {
            fputs("Error: iPhone Mirroring isn't running.\n", stderr)
            return 1
        }
        guard let window = LiveMirroringProbe.axMainWindow(pid: app.processIdentifier) else {
            fputs("Error: iPhone Mirroring has no window open.\n", stderr)
            return 1
        }
        if var target = options.move {
            let result = AXValueCreate(.cgPoint, &target).map {
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, $0)
            } ?? .failure
            guard result == .success else {
                fputs("Error: macOS didn't move the iPhone Mirroring window (AX error \(result.rawValue)).\n", stderr)
                return 1
            }
        }
        if options.stage {
            addToStage(window)
        }
        if options.raise {
            // Activating puts the app's windows above other apps'; the raise orders the mirror first among them.
            _ = app.activate()
            AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        }
        guard let geometry = WindowListHelper.geometryFromAXElement(window) else {
            fputs("Error: the iPhone Mirroring window's frame couldn't be read.\n", stderr)
            return 1
        }
        print(json(CGRect(origin: geometry.position, size: geometry.size)))
        return 0
    }
}
