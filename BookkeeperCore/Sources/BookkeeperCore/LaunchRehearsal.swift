import Foundation

public enum LaunchRehearsal {
    public static let argument = "--rehearse-launch"

    public static func requestedDirectory(arguments: [String] = CommandLine.arguments) -> URL? {
        guard let i = arguments.firstIndex(of: argument), i + 1 < arguments.count else { return nil }
        let path = arguments[i + 1].trimmingCharacters(in: .whitespaces)
        return path.isEmpty ? nil : DataRoot.folder(path)
    }

    public static func isSafe(_ dir: URL, liveRoot: URL = DataRoot.url) -> Bool {
        dir.standardizedFileURL == liveRoot.standardizedFileURL
            && dir.standardizedFileURL != DataRoot.defaultURL.standardizedFileURL
    }
}
