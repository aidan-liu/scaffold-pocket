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
// ABOUTME: The phone is busy: a file a running skill test, compile, recording or tape holds, so nothing else drives the phone meanwhile.
// ABOUTME: Other commands refuse to start and servers refuse input while a live process holds it; a dead holder's file is ignored.

import Darwin
import Foundation
import HelperLib

/// One phone, one driver. A Pocket automation's run is a `scaffold-pocket test`,
/// and its taps land wherever the phone is, so an agent tapping at the same time
/// (building another automation, say) would send both off course. The command
/// that drives the phone holds this file while it runs; every other command
/// refuses to start and every server refuses input until it is gone.
enum PhoneBusy {

    /// What the busy file holds.
    struct Holder: Codable, Equatable {
        let pid: Int32
        /// What holds the phone, in words: "a Pocket automation or skill test".
        let what: String
        /// When it started, ISO 8601.
        let since: String
        /// Set on a holder read from scaffold-screen's file: the Mac's pointer and keyboard, not the phone.
        var onMac: Bool? = nil
    }

    static let fileName = "busy.json"

    /// scaffold-screen's busy file. A Desktop automation's screen steps drive the
    /// Mac's pointer and keyboard, which Pocket's input goes through too, so Pocket
    /// waits while one runs. Only read here: nothing else is shared with it.
    static var screenPath: String {
        let home = ProcessInfo.processInfo.environment["SCAFFOLD_SCREEN_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? NSHomeDirectory() + "/.scaffold-screen"
        return home + "/" + fileName
    }

    /// The live scaffold-screen run holding the Mac's pointer and keyboard, or nil.
    static func screenHolder(at path: String = screenPath, alive: (Int32) -> Bool = isAlive) -> Holder? {
        guard var holder = otherHolder(at: path, alive: alive) else { return nil }
        holder.onMac = true
        return holder
    }

    /// Whoever keeps Pocket's input off now: another Pocket command, or a screen run on the Mac.
    static func blocker() -> Holder? {
        otherHolder() ?? screenHolder()
    }

    static var path: String { PermissionPolicy.globalConfigDir + "/" + fileName }

    /// The live process holding the phone, other than this one, or nil. A file
    /// whose process has exited (killed, crashed) holds nothing.
    static func otherHolder(at path: String = path, me: Int32 = getpid(),
                            alive: (Int32) -> Bool = isAlive) -> Holder? {
        guard let data = FileManager.default.contents(atPath: path),
              let holder = try? JSONDecoder().decode(Holder.self, from: data),
              holder.pid != me, alive(holder.pid)
        else { return nil }
        return holder
    }

    static func isAlive(_ pid: Int32) -> Bool {
        pid > 0 && (kill(pid, 0) == 0 || errno == EPERM)
    }

    /// Takes the phone for this process. Returns the holder that already has it,
    /// or nil once this process holds it.
    static func acquire(_ what: String, at path: String = path, now: Date = Date()) -> Holder? {
        let me = Holder(pid: getpid(), what: what, since: ISO8601DateFormatter().string(from: now))
        guard let data = try? JSONEncoder().encode(me) else { return nil }
        try? FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        for _ in 0..<2 {
            // O_EXCL: of two commands starting at once, one creates the file and the other sees it.
            let fd = open(path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            if fd >= 0 {
                _ = data.withUnsafeBytes { write(fd, $0.baseAddress, data.count) }
                close(fd)
                return nil
            }
            if let holder = otherHolder(at: path) { return holder }
            // Left by a process that exited, or by this one: take it over.
            unlink(path)
        }
        return nil
    }

    /// Gives the phone back, if this process holds it.
    static func release(at path: String = path) {
        guard let data = FileManager.default.contents(atPath: path),
              let holder = try? JSONDecoder().decode(Holder.self, from: data),
              holder.pid == getpid()
        else { return }
        unlink(path)
    }

    /// Runs `body` holding the phone, or refuses with exit code 1 while another
    /// process holds it.
    static func during(_ what: String, at path: String = path, screenPath: String = screenPath,
                       _ body: () -> Int32) -> Int32 {
        if let holder = screenHolder(at: screenPath) ?? acquire(what, at: path) {
            fputs("Error: \(busyLine(holder)) Wait for it to finish, then try again.\n", stderr)
            return 1
        }
        defer { release(at: path) }
        return body()
    }

    /// "The phone is busy with … (since …, process …)."
    static func busyLine(_ holder: Holder) -> String {
        if holder.onMac == true {
            return "This Mac's pointer and keyboard are busy with \(holder.what) (since \(holder.since), process \(holder.pid))."
        }
        return "The phone is busy with \(holder.what) (since \(holder.since), process \(holder.pid))."
    }

    /// Why a call to `tool` is refused while `holder` drives the phone, or nil.
    /// Reads and lifting a held finger always go through, as with the owner's pause.
    static func refusal(tool: String, arguments: [String: JSONValue] = [:], holder: Holder?) -> String? {
        guard let holder, OwnerPause.stops(tool) else { return nil }
        if tool == "touch", let action = arguments["action"]?.asString(),
           action == "end" || action == "cancel" { return nil }
        return "\(busyLine(holder)) '\(tool)' was not sent, so the two don't tap over each other. "
            + "Screen reads still work. Wait for it to finish, then try again."
    }
}
