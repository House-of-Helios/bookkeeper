import Foundation

public actor PriceHistoryCache {
    private let dir: URL
    private static let ttl: TimeInterval = 15 * 60

    public init(directory: URL? = nil) {
        dir = (directory ?? DataRoot.url)
            .appendingPathComponent("pricehistory", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    public func points(for key: String, days: Int) -> [PricePoint]? {
        let url = fileURL(key, days)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modified = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(modified) < Self.ttl,
              let data = try? Data(contentsOf: url),
              let points = try? JSONDecoder().decode([PricePoint].self, from: data)
        else { return nil }
        return points
    }

    public func store(_ points: [PricePoint], for key: String, days: Int) {
        guard let data = try? JSONEncoder().encode(points) else { return }
        try? data.write(to: fileURL(key, days))
    }

    private func fileURL(_ key: String, _ days: Int) -> URL {
        let safe = key.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return dir.appendingPathComponent("\(safe)_\(days)d.json")
    }
}
