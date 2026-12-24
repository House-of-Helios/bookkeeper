import Foundation

public final class HistoryStore: Sendable {
    private let fileURL: URL
    public let directory: URL

    public init(directory: URL? = nil) {
        let base = directory ?? DataRoot.url
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        self.directory = base
        fileURL = base.appendingPathComponent("history.csv")
    }

    public struct Point: Sendable, Equatable, Codable {
        public let date: Date
        public let total: Decimal
        public let breakdown: [String: Decimal]

        public init(date: Date, total: Decimal, breakdown: [String: Decimal] = [:]) {
            self.date = date
            self.total = total
            self.breakdown = breakdown
        }
    }

    public var stamp: Date? {
        (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[.modificationDate] as? Date
    }

    public func load() -> [Point] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        return text.split(separator: "\n")
            .compactMap(Self.parse)
            .sorted { $0.date < $1.date }
    }

    static func parse(_ line: Substring) -> Point? {
        let p = line.components(separatedBy: "\t")
        guard p.count >= 2, let ts = Double(p[0]), let v = decimal(p[1]) else { return nil }
        var breakdown: [String: Decimal] = [:]
        if p.count >= 3, !p[2].isEmpty,
           let data = p[2].data(using: .utf8),
           let raw = try? JSONDecoder().decode([String: String].self, from: data) {
            for (name, amount) in raw {
                if let d = decimal(amount) { breakdown[name] = d }
            }
        }
        return Point(date: Date(timeIntervalSince1970: ts), total: v, breakdown: breakdown)
    }

    private static func decimal(_ s: String) -> Decimal? {
        Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func string(_ d: Decimal) -> String {
        NSDecimalNumber(decimal: d).description(withLocale: Locale(identifier: "en_US_POSIX"))
    }

    public enum Cadence: String, CaseIterable, Sendable {
        case monthly, twiceMonthly, manual
    }

    public static func isDue(_ cadence: Cadence, marks: [Date], now: Date = Date(),
                             calendar: Calendar = .current) -> Bool {
        func period(_ d: Date) -> [Int] {
            let c = calendar.dateComponents([.year, .month, .day], from: d)
            let half = cadence == .twiceMonthly ? ((c.day ?? 1) <= 15 ? 0 : 1) : 0
            return [c.year ?? 0, c.month ?? 0, half]
        }
        guard cadence != .manual else { return false }
        let current = period(now)
        return !marks.contains { period($0) == current }
    }

    @discardableResult
    public func archive(total: Decimal, breakdown: [String: Decimal] = [:],
                        on date: Date = Date(),
                        calendar: Calendar = .current) -> Bool {
        guard total > 0 else { return false }
        let kept = load().filter { !calendar.isDate($0.date, inSameDayAs: date) }
        write(kept + [Point(date: date, total: total, breakdown: breakdown)])
        return true
    }

    public func hasMark(on date: Date = Date(), calendar: Calendar = .current) -> Bool {
        load().contains { calendar.isDate($0.date, inSameDayAs: date) }
    }

    public func renameWallet(from old: String, to new: String) {
        guard old != new else { return }
        let points = load()
        guard points.contains(where: { $0.breakdown[old] != nil }) else { return }
        write(points.map { p in
            guard let value = p.breakdown[old] else { return p }
            var b = p.breakdown
            b[old] = nil
            b[new, default: 0] += value
            return Point(date: p.date, total: p.total, breakdown: b)
        })
    }

    public func removeWallet(_ name: String) {
        let points = load()
        guard points.contains(where: { $0.breakdown[name] != nil }) else { return }
        write(points.compactMap { p in
            guard let value = p.breakdown[name] else { return p }
            var b = p.breakdown
            b[name] = nil
            let total = p.total - value
            guard total > 0 else { return nil }
            return Point(date: p.date, total: total, breakdown: b)
        })
    }

    private func write(_ points: [Point]) {
        let body = points
            .sorted { $0.date < $1.date }
            .map { p -> String in
                var line = "\(p.date.timeIntervalSince1970)\t\(Self.string(p.total))"
                if !p.breakdown.isEmpty {
                    let raw = p.breakdown.mapValues(Self.string)
                    if let data = try? JSONEncoder().encode(raw),
                       let json = String(data: data, encoding: .utf8) {
                        line += "\t" + json
                    }
                }
                return line
            }
            .joined(separator: "\n")
        try? (body + "\n").write(to: fileURL, atomically: true, encoding: .utf8)
    }
}
