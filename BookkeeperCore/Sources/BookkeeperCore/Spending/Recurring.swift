import Foundation

public struct RecurringCharge: Equatable, Sendable, Identifiable {
    public var id: String { name }
    public var name: String
    public var categoryId: String
    public var amount: Decimal
    public var day: Int
    public var last: Day
    public var next: Day
    public var months: Int
}

extension SpendingStore {
    public func recurring() -> [RecurringCharge] {
        cachedRecurring {
            let spends = transactions.filter { $0.effectiveKind == .spend && $0.amount < 0 }
            guard let end = transactions.last?.date else { return [] }
            let byName = Dictionary(grouping: spends, by: \.displayName)
            var found: [RecurringCharge] = []
            for (name, lines) in byName where lines.count >= 3 {
                let sorted = lines.sorted { $0.date > $1.date }
                let newest = sorted[0]
                guard end.days(since: newest.date) <= 45 else { continue }
                let base = -newest.amount
                let tolerance = max(Decimal(1), (base * Decimal(string: "0.075")!).rounded())
                var months = 1
                var m = newest.date.yearMonth.previous
                while sorted.contains(where: { t in
                    t.date.yearMonth == m && abs(-t.amount - base) <= tolerance
                        && abs(t.date.day - Self.clampedDay(newest.date.day, in: m)) <= 3
                }) {
                    months += 1
                    m = m.previous
                }
                guard months >= 3 else { continue }
                let nm = newest.date.yearMonth.next
                let next = Day(nm.year, nm.month, Self.clampedDay(newest.date.day, in: nm))
                found.append(RecurringCharge(name: name, categoryId: newest.effectiveCategoryId, amount: base,
                                             day: newest.date.day, last: newest.date, next: next, months: months))
            }
            return found.sorted { ($0.amount, $1.name) > ($1.amount, $0.name) }
        }
    }

    static func clampedDay(_ day: Int, in m: Month) -> Int {
        var d = min(day, 31)
        while Day(year: m.year, month: m.month, day: d) == nil { d -= 1 }
        return d
    }
}

private extension Decimal {
    func rounded() -> Decimal {
        var v = self, r = Decimal()
        NSDecimalRound(&r, &v, 0, .plain)
        return r
    }
}
