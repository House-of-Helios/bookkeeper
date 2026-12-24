import Foundation
import AppKit
import BookkeeperCore

enum AppInstaller {
    static var installed: URL { Bundle.main.bundleURL }

    static func stage(from sourceApp: URL) async -> String? {
        let installed = installed
        var isDir: ObjCBool = false
        guard sourceApp.pathExtension == "app",
              FileManager.default.fileExists(atPath: sourceApp.path, isDirectory: &isDir), isDir.boolValue
        else { return "The update didn't unpack to a Bookkeeper.app." }
        let staged = AppSwap.stagedURL(for: installed)
        let bundleId = Bundle.main.bundleIdentifier ?? "com.houseofhelios.bookkeeper"

        return await Task.detached {
            try? FileManager.default.removeItem(at: staged)
            guard run("/usr/bin/ditto", [sourceApp.path, staged.path]).ok else {
                try? FileManager.default.removeItem(at: staged)
                return "Couldn't copy the update."
            }
            let check = run("/usr/bin/codesign", ["--verify", "--strict", "--deep", "-R", "=identifier \"\(bundleId)\"", staged.path])
            guard check.ok else {
                try? FileManager.default.removeItem(at: staged)
                return "The update didn't check out (its signature), so it wasn't installed."
            }
            return nil
        }.value
    }

    @MainActor
    static func finish() -> String? {
        let installed = installed
        let staged = AppSwap.stagedURL(for: installed)
        TorService.shared.stopProcess()
        do { try AppSwap.swap(installed: installed, staged: staged) } catch {
            TorService.shared.apply()
            return "Couldn't swap in the update — Bookkeeper is unchanged."
        }
        guard run("/usr/bin/open", ["-n", installed.path]).ok else {
            return "Update installed — open Bookkeeper again to finish."
        }
        NSApp.terminate(nil)
        return nil
    }

    nonisolated private static func run(_ tool: String, _ args: [String],
                                        limit: TimeInterval = 120) -> (ok: Bool, why: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let err = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = err
        do { try p.run() } catch { return (false, "couldn't start \(tool): \(error.localizedDescription)") }
        let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: timer)
        let text = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        p.waitUntilExit()
        timer.cancel()
        if p.terminationStatus == 0 { return (true, "") }
        if p.terminationReason == .uncaughtSignal { return (false, "stopped after \(Int(limit))s") }
        let last = text.split(separator: "\n").last.map(String.init) ?? ""
        return (false, last.isEmpty ? "exit \(p.terminationStatus)" : last)
    }
}
