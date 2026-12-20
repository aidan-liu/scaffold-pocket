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
// ABOUTME: 3, 2, 1 over the iPhone Mirroring window before `test` or `tape play` starts tapping.
// ABOUTME: A click-through panel that never takes focus, shown on the main thread, gone before the first step.

import AppKit
import Foundation
import HelperLib

/// The countdown a run shows before it drives the phone, so the person sees it
/// coming and keeps their hands off. Runs synchronously on the main thread.
enum RunCountdown {
    static let defaultSeconds = 3

    /// Seconds to count from: the `countdown` setting (`SCAFFOLD_POCKET_COUNTDOWN`),
    /// 0 to 10, 3 when unset or unreadable.
    static var seconds: Int {
        let raw = ProcessInfo.processInfo.environment["SCAFFOLD_POCKET_COUNTDOWN"] ?? ""
        guard let value = Int(raw.trimmingCharacters(in: .whitespaces)) else { return defaultSeconds }
        return min(max(value, 0), 10)
    }

    /// Where the panel's centre goes, in AppKit's bottom-left screen coordinates:
    /// the middle of the mirroring window (`windowCenter`, top-left coordinates),
    /// or of the main screen without one.
    static func center(windowCenter: CGPoint?, mainScreenHeight: CGFloat, screenFrame: CGRect) -> CGPoint {
        guard let windowCenter else { return CGPoint(x: screenFrame.midX, y: screenFrame.midY) }
        return CGPoint(x: windowCenter.x, y: mainScreenHeight - windowCenter.y)
    }

    /// Counts down from `seconds` over `window`, one number a second, then hides.
    /// Does nothing for 0, or with no screen to draw on.
    static func show(seconds: Int = seconds, over window: WindowInfo?) {
        guard seconds > 0, let main = NSScreen.screens.first else { return }
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited { app.setActivationPolicy(.accessory) }

        let number = NSTextField(labelWithString: "\(seconds)")
        number.font = .monospacedDigitSystemFont(ofSize: 64, weight: .semibold)
        number.textColor = .white
        number.alignment = .center
        let caption = NSTextField(labelWithString: "Scaffold Pocket")
        caption.font = .systemFont(ofSize: 12, weight: .medium)
        caption.textColor = NSColor.white.withAlphaComponent(0.75)
        caption.alignment = .center
        let column = NSStackView(views: [number, caption])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = 2
        column.edgeInsets = NSEdgeInsets(top: 16, left: 36, bottom: 16, right: 36)

        let size = column.fittingSize
        let windowCenter = window.map { CGPoint(x: $0.position.x + $0.size.width / 2, y: $0.position.y + $0.size.height / 2) }
        let middle = center(windowCenter: windowCenter, mainScreenHeight: main.frame.height,
                            screenFrame: (NSScreen.main ?? main).visibleFrame)
        let frame = NSRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2,
                           width: size.width, height: size.height)

        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.appearance = NSAppearance(named: .darkAqua)
        background.maskImage = roundedMask(16)
        background.addSubview(column)
        column.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            column.topAnchor.constraint(equalTo: background.topAnchor),
            column.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])

        let panel = CountdownPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        panel.contentView = background
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary, .transient]
        panel.setAccessibilityLabel("Scaffold Pocket starts in \(seconds)")
        panel.orderFrontRegardless()

        for left in stride(from: seconds, to: 0, by: -1) {
            number.stringValue = "\(left)"
            panel.display()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
        }
        panel.orderOut(nil)
        // Let the window server take it off screen before the first screen read.
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    }

    static func roundedMask(_ radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Never takes the keyboard or a click.
private final class CountdownPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
