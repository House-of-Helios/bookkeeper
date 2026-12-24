import Foundation

public enum BookkeeperLog {
    private static let fileURL: URL = {
        let dir = DataRoot.url
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("debug.log")
    }()

    public static func note(_ message: String) {
        let line = ISO8601DateFormatter().string(from: Date()) + "  " + redactAddresses(message) + "\n"
        let data = Data(line.utf8)
        if let h = try? FileHandle(forWritingTo: fileURL) {
            h.seekToEndOfFile(); h.write(data); try? h.close()
        } else {
            try? data.write(to: fileURL)
        }
    }

    static func redactAddresses(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "0x[0-9a-fA-F]{40}") else { return s }
        let range = NSRange(s.startIndex..., in: s)
        return re.stringByReplacingMatches(in: s, range: range, withTemplate: "0x…REDACTED")
    }
}
