import Foundation

public enum AppSwap {

    public static func stagedURL(for installed: URL) -> URL {
        installed.deletingLastPathComponent().appendingPathComponent(".\(installed.lastPathComponent).update")
    }

    public static func oldURL(for installed: URL) -> URL {
        installed.deletingLastPathComponent().appendingPathComponent(".\(installed.lastPathComponent).old")
    }

    public static func leftovers(for installed: URL) -> [URL] {
        let name = installed.deletingPathExtension().lastPathComponent
        let previous = installed.deletingLastPathComponent()
            .appendingPathComponent("\(name) (previous)").appendingPathExtension("app")
        return [stagedURL(for: installed), oldURL(for: installed), previous]
    }

    public enum Failure: Error, Equatable {
        case couldNotMoveAside
        case couldNotMoveIn
    }

    public static func swap(installed: URL, staged: URL, fileManager fm: FileManager = .default) throws {
        let old = oldURL(for: installed)
        try? fm.removeItem(at: old)
        do { try fm.moveItem(at: installed, to: old) } catch {
            try? fm.removeItem(at: staged)
            throw Failure.couldNotMoveAside
        }
        do { try fm.moveItem(at: staged, to: installed) } catch {
            try? fm.moveItem(at: old, to: installed)
            try? fm.removeItem(at: staged)
            throw Failure.couldNotMoveIn
        }
        try? fm.removeItem(at: old)
    }

    @discardableResult
    public static func clearLeftovers(for installed: URL, fileManager fm: FileManager = .default) -> [URL] {
        leftovers(for: installed).filter { fm.fileExists(atPath: $0.path) && (try? fm.removeItem(at: $0)) != nil }
    }
}
