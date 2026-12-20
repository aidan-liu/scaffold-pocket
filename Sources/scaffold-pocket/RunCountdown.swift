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
    /// `onTick` hears each number as it's shown.
    static func show(seconds: Int = seconds, over window: WindowInfo?, onTick: (Int) -> Void = { _ in }) {
        guard seconds > 0, let main = NSScreen.screens.first else { return }
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited { app.setActivationPolicy(.accessory) }

        let number = NSTextField(labelWithString: "\(seconds)")
        number.font = .monospacedDigitSystemFont(ofSize: 72, weight: .semibold)
        number.textColor = .white
        number.alignment = .center
        let column = NSStackView(views: [number])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = 2
        column.edgeInsets = NSEdgeInsets(top: 18, left: 40, bottom: 20, right: 40)

        let size = column.fittingSize
        let windowCenter = window.map { CGPoint(x: $0.position.x + $0.size.width / 2, y: $0.position.y + $0.size.height / 2) }
        let middle = center(windowCenter: windowCenter, mainScreenHeight: main.frame.height,
                            screenFrame: (NSScreen.main ?? main).visibleFrame)
        let frame = NSRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2,
                           width: size.width, height: size.height)

        let panel = HUDPanel.make(content: column, frame: frame, corner: 16,
                                  label: "Scaffold Pocket starts in \(seconds)")

        for left in stride(from: seconds, to: 0, by: -1) {
            number.stringValue = "\(left)"
            onTick(left)
            panel.display()
            RunLoop.main.run(until: Date().addingTimeInterval(1))
        }
        panel.orderOut(nil)
        // Let the window server take it off screen before the first screen read.
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    }
}

/// A dark, click-through panel that never takes focus, on every Space: the
/// countdown, and the corner badge while a recording runs.
enum HUDPanel {
    static func make(content: NSView, frame: NSRect, corner: CGFloat, label: String) -> NSPanel {
        let background = NSVisualEffectView()
        background.material = .hudWindow
        background.state = .active
        background.blendingMode = .behindWindow
        background.appearance = NSAppearance(named: .darkAqua)
        background.maskImage = roundedMask(corner)
        background.addSubview(content)
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            content.topAnchor.constraint(equalTo: background.topAnchor),
            content.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        let panel = ClickThroughPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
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
        panel.setAccessibilityLabel(label)
        panel.orderFrontRegardless()
        return panel
    }

    /// "Recording · ⌘Q to finish" in the screen's top-right corner, until it's closed.
    static func recordingBadge() -> NSPanel? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        let app = NSApplication.shared
        if app.activationPolicy() == .prohibited { app.setActivationPolicy(.accessory) }
        let text = NSTextField(labelWithString: "Recording")
        text.font = .systemFont(ofSize: 13, weight: .semibold)
        text.textColor = .white
        let key = NSTextField(labelWithString: "⌘Q to finish")
        key.font = .systemFont(ofSize: 11, weight: .medium)
        key.textColor = NSColor.white.withAlphaComponent(0.75)
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.layer?.cornerRadius = 4
        dot.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([dot.widthAnchor.constraint(equalToConstant: 8), dot.heightAnchor.constraint(equalToConstant: 8)])
        let row = NSStackView(views: [dot, text, key])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 10
        row.edgeInsets = NSEdgeInsets(top: 11, left: 16, bottom: 11, right: 16)
        let size = row.fittingSize
        let visible = screen.visibleFrame
        let frame = NSRect(x: visible.maxX - size.width - 20, y: visible.maxY - size.height - 20,
                           width: size.width, height: size.height)
        return make(content: row, frame: frame, corner: 12, label: "Recording. Press Command Q to finish.")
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

/// ⌘Q while a recording runs: swallowed, so iPhone Mirroring doesn't quit, and the
/// recording finishes. Only ⌘ with Q; ⌘⇧Q and the rest pass through.
final class FinishKey {
    static let qKey: Int64 = 12
    private var tap: CFMachPort?
    private var swallowUp = false
    private let onFinish: () -> Void

    init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

    /// Catches ⌘Q on the current run loop. False when macOS won't allow it.
    func start() -> Bool {
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let made = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let key = Unmanaged<FinishKey>.fromOpaque(refcon).takeUnretainedValue()
            return key.handle(type, event) ? nil : Unmanaged.passUnretained(event)
        }, userInfo: me) else { return false }
        tap = made
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, made, 0), .commonModes)
        CGEvent.tapEnable(tap: made, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        tap = nil
    }

    static func isFinish(_ flags: CGEventFlags) -> Bool {
        flags.contains(.maskCommand) && !flags.contains(.maskShift)
            && !flags.contains(.maskAlternate) && !flags.contains(.maskControl)
    }

    /// True to swallow the event.
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard event.getIntegerValueField(.keyboardEventKeycode) == Self.qKey else { return false }
        if type == .keyUp {
            defer { swallowUp = false }
            return swallowUp
        }
        guard Self.isFinish(event.flags) else { return false }
        swallowUp = true
        onFinish()
        return true
    }
}

/// Never takes the keyboard or a click.
final class ClickThroughPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
