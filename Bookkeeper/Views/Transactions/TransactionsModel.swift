import SwiftUI
import BookkeeperCore

@Observable
final class TransactionsModel {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", spend = "Spending", income = "Income", transfer = "Transfers", review = "To review"
        var id: String { rawValue }
    }

    var filter: Filter = .all
    var query = ""
    var editing: String?
    var editStartsAllLikeThis = false
    var editOpensForm = false

    struct MonthGroup: Identifiable {
        var month: Month
        var lines: [BankTransaction]
        var spent: Double
        var id: Month { month }
    }

    func lines(_ store: SpendingStore) -> [BankTransaction] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.transactions.reversed().filter { t in
            switch filter {
            case .all: break
            case .spend: if t.effectiveKind != .spend { return false }
            case .income: if t.effectiveKind != .income { return false }
            case .transfer: if t.effectiveKind != .transfer { return false }
            case .review: if !t.needsReview { return false }
            }
            guard !q.isEmpty else { return true }
            return t.displayName.lowercased().contains(q)
                || t.rawDescription.lowercased().contains(q)
                || String(format: "%.2f", abs(t.amount.double)).contains(q)
        }
    }

    static func months(_ lines: [BankTransaction]) -> [MonthGroup] {
        var out: [MonthGroup] = []
        for t in lines {
            let m = t.date.yearMonth
            if out.last?.month != m { out.append(MonthGroup(month: m, lines: [], spent: 0)) }
            out[out.count - 1].lines.append(t)
            out[out.count - 1].spent += t.spendAmount.double
        }
        return out
    }

    static func firstLines(_ groups: [MonthGroup], _ n: Int) -> [MonthGroup] {
        var left = n, out: [MonthGroup] = []
        for var g in groups where left > 0 {
            g.lines = Array(g.lines.prefix(left))
            left -= g.lines.count
            out.append(g)
        }
        return out
    }
}

extension Fmt {
    static let monthLongNames = ["January", "February", "March", "April", "May", "June", "July",
                                 "August", "September", "October", "November", "December"]
    static func monthLong(_ m: Month) -> String { "\(monthLongNames[m.month - 1]) \(m.year)" }
    static func signedCents(_ v: Double) -> String { (v < 0 ? "−" : "+") + usdCents(v) }
}
