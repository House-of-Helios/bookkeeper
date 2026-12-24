import Foundation

public enum TorCache {
    public static let limit: Int64 = 64 * 1024 * 1024

    @discardableResult
    public static func trim(_ cache: URL, limit: Int64 = TorCache.limit) -> Bool {
        guard size(of: cache) > limit else { return false }
        return (try? FileManager.default.removeItem(at: cache)) != nil
    }

    static func size(of dir: URL) -> Int64 {
        guard let files = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in files {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }
}
