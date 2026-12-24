import Foundation

public enum DataRoot {
    public static let argument = "--data-dir"
    public static let environmentKey = "BOOKKEEPER_DATA_DIR"
    public static let infoKey = "BookkeeperDataDir"

    public static let url: URL = resolve(arguments: CommandLine.arguments,
                                         environment: ProcessInfo.processInfo.environment,
                                         info: Bundle.main.infoDictionary ?? [:],
                                         fallback: isUnderTest ? testURL : defaultURL)

    static var isUnderTest: Bool { NSClassFromString("XCTestCase") != nil }

    private static var testURL: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("bookkeeper-test-root-\(ProcessInfo.processInfo.processIdentifier)",
                                    isDirectory: true)
    }

    public static var defaultURL: URL {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Bookkeeper", isDirectory: true)
    }

    public static func resolve(arguments: [String], environment: [String: String],
                               info: [String: Any] = [:],
                               fallback: @autoclosure () -> URL = defaultURL) -> URL {
        if let rehearsal = LaunchRehearsal.requestedDirectory(arguments: arguments) {
            return rehearsal
        }
        if let i = arguments.firstIndex(of: argument), i + 1 < arguments.count {
            let path = arguments[i + 1].trimmingCharacters(in: .whitespaces)
            if !path.isEmpty { return folder(path) }
        }
        if let path = environment[environmentKey]?.trimmingCharacters(in: .whitespaces),
           !path.isEmpty {
            return folder(path)
        }
        if let path = (info[infoKey] as? String)?.trimmingCharacters(in: .whitespaces),
           !path.isEmpty {
            return folder(path)
        }
        return fallback()
    }

    static func folder(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
            .standardizedFileURL
    }

    public static func prepareForLaunch(at root: URL = url) {
        V1Backup.runIfNeeded(root: root)
        SpendingFolder.ensure(root: root)
        SpendingFolder.upgrade(root: root)
    }
}

public enum V1Backup {
    public static let folderName = "pre-2.0.0"
    public static let files = ["wallets.txt", "history.csv", "quotes.json"]

    public static func directory(in root: URL) -> URL {
        root.appendingPathComponent("backups", isDirectory: true)
            .appendingPathComponent(folderName, isDirectory: true)
    }

    @discardableResult
    public static func runIfNeeded(root: URL) -> [String] {
        let fm = FileManager.default
        let dest = directory(in: root)
        guard !fm.fileExists(atPath: dest.path) else { return [] }
        let present = files.filter { fm.fileExists(atPath: root.appendingPathComponent($0).path) }
        guard !present.isEmpty else { return [] }

        let backups = dest.deletingLastPathComponent()
        let staging = backups.appendingPathComponent(".\(folderName)-\(UUID().uuidString)",
                                                     isDirectory: true)
        do {
            try fm.createDirectory(at: backups, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: staging, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            for name in present {
                let to = staging.appendingPathComponent(name)
                try fm.copyItem(at: root.appendingPathComponent(name), to: to)
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: to.path)
            }
            try fm.moveItem(at: staging, to: dest)
            return present
        } catch {
            try? fm.removeItem(at: staging)
            return []
        }
    }
}

public enum SpendingFolder {
    public static let schemaVersion = 1

    public static func directory(in root: URL) -> URL {
        root.appendingPathComponent("spending", isDirectory: true)
    }

    public static func ensure(root: URL) {
        let fm = FileManager.default
        let dir = directory(in: root)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        let schema = dir.appendingPathComponent("schema.json")
        guard !fm.fileExists(atPath: schema.path) else { return }
        let text = "{ \"version\": \(schemaVersion) }\n"
        try? text.write(to: schema, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: schema.path)
    }

    public static func storedVersion(in dir: URL) -> Int? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("schema.json")),
              let map = try? JSONDecoder().decode([String: Int].self, from: data) else { return nil }
        return map["version"]
    }

    public static let migrations: [Int: (URL) throws -> Void] = [:]

    public enum Upgrade: Equatable {
        case current
        case migrated(from: Int, to: Int)
        case newer(Int)
        case failed(at: Int, why: String)
    }

    @discardableResult
    public static func upgrade(root: URL,
                               steps: [Int: (URL) throws -> Void] = migrations,
                               current: Int = schemaVersion) -> Upgrade {
        let dir = directory(in: root)
        guard var version = storedVersion(in: dir) else { return .current }
        if version > current { return .newer(version) }
        guard version < current else { return .current }
        let from = version
        do {
            try backUp(dir, as: "pre-v\(current)-\(Int(Date().timeIntervalSince1970))")
            while version < current {
                guard let step = steps[version] else {
                    throw NSError(domain: "Bookkeeper", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: "no step from version \(version)"])
                }
                try step(dir)
                version += 1
                try stamp(version, in: dir)
            }
            return .migrated(from: from, to: current)
        } catch {
            return .failed(at: version, why: error.localizedDescription)
        }
    }

    private static func stamp(_ version: Int, in dir: URL) throws {
        let url = dir.appendingPathComponent("schema.json")
        try "{ \"version\": \(version) }\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private static func backUp(_ dir: URL, as name: String) throws {
        let fm = FileManager.default
        let backups = dir.appendingPathComponent("backups", isDirectory: true)
        let staging = backups.appendingPathComponent(".\(name)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        do {
            for item in try fm.contentsOfDirectory(atPath: dir.path) where item != "backups" {
                try fm.copyItem(at: dir.appendingPathComponent(item), to: staging.appendingPathComponent(item))
            }
            try fm.moveItem(at: staging, to: backups.appendingPathComponent(name, isDirectory: true))
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }
}
