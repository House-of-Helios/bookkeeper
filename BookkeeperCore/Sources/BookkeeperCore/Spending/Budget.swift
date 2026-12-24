import Foundation

public struct BudgetGroup: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let categoryIds: [String]

    public static let all: [BudgetGroup] = [
        BudgetGroup(id: "food", name: "Food", categoryIds: ["groc", "eat", "cafe"]),
        BudgetGroup(id: "home", name: "Home", categoryIds: ["home", "util", "house"]),
        BudgetGroup(id: "bills", name: "Bills", categoryIds: ["ins", "tax", "debt", "fee"]),
        BudgetGroup(id: "around", name: "Getting around", categoryIds: ["move", "trip"]),
        BudgetGroup(id: "self", name: "Looking after you", categoryIds: ["heal", "fit", "care", "wear"]),
        BudgetGroup(id: "fun", name: "Fun", categoryIds: ["fun", "subs", "shop"]),
        BudgetGroup(id: "others", name: "Others", categoryIds: ["gift", "pet", "edu"]),
        BudgetGroup(id: "rest", name: "The rest", categoryIds: ["cash", CategoryBook.fallbackId]),
    ]

    public static func of(_ categoryId: String) -> BudgetGroup? { all.first { $0.categoryIds.contains(categoryId) } }
}

public struct BudgetBook: Codable, Hashable, Sendable {
    public var plans: [String: Decimal]
    public var since: [String: Month]

    public init(plans: [String: Decimal] = [:], since: [String: Month] = [:]) {
        self.plans = plans; self.since = since
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        plans = try c.decodeIfPresent([String: Decimal].self, forKey: .plans) ?? [:]
        since = try c.decodeIfPresent([String: Month].self, forKey: .since) ?? [:]
    }
}

public struct BudgetLine: Equatable, Sendable {
    public var category: SpendingCategory
    public var plan: Decimal
    public var guessed: Bool
    public var carried: Decimal
    public var spent: Decimal
    public var available: Decimal { plan + carried }
    public var left: Decimal { available - spent }
}

public struct BudgetGroupLine: Equatable, Sendable {
    public var group: BudgetGroup
    public var lines: [BudgetLine]
    public var available: Decimal { lines.reduce(0) { $0 + $1.available } }
    public var spent: Decimal { lines.reduce(0) { $0 + $1.spent } }
    public var left: Decimal { available - spent }
}

public struct BudgetMonth: Equatable, Sendable {
    public var month: Month
    public var income: Decimal
    public var groups: [BudgetGroupLine]
    public var overspentBefore: Decimal
    public var spent: Decimal { groups.reduce(0) { $0 + $1.spent } }
    public var plan: Decimal { groups.flatMap(\.lines).reduce(0) { $0 + $1.plan } }
    public var kept: Decimal { income - spent }
    public var unplanned: Decimal { income - plan - overspentBefore }
}

extension SpendingStore {
    public var budgetMonths: [Month] { monthlyTotals(everyday: false).filter { $0.total != 0 }.map(\.month) }

    public func setPlan(_ categoryId: String, _ amount: Decimal?, from month: Month? = nil) {
        var book = budget
        if let amount, amount > 0 {
            book.plans[categoryId] = amount
            if book.since[categoryId] == nil { book.since[categoryId] = month ?? budgetMonths.last }
        } else {
            book.plans[categoryId] = nil
            book.since[categoryId] = nil
        }
        setBudget(book)
    }

    public func keepGuesses(in month: Month) {
        var book = budget
        for line in budget(for: month).groups.flatMap(\.lines) where line.guessed && line.plan > 0 {
            book.plans[line.category.id] = line.plan
            book.since[line.category.id] = month
        }
        setBudget(book)
    }

    public func guessedPlan(_ categoryId: String, before month: Month) -> Decimal? {
        averageSpend(categoryId, months: 3, before: month).map { avg in
            Decimal((NSDecimalNumber(decimal: avg).doubleValue / 10).rounded(.up) * 10)
        }
    }

    public func spent(_ categoryId: String, in month: Month) -> Decimal {
        spend(byCategoryIn: month...month, everyday: false).first { $0.category.id == categoryId }?.total ?? 0
    }

    public func averageSpend(_ categoryId: String, months: Int, before month: Month) -> Decimal? {
        let earlier = budgetMonths.filter { $0 < month }.suffix(months)
        guard let first = earlier.first, let last = earlier.last else { return nil }
        let total = spend(byCategoryIn: first...last, everyday: false)
            .first { $0.category.id == categoryId }?.total ?? 0
        return total > 0 ? total / Decimal(earlier.count) : nil
    }

    func carry(into month: Month) -> (carried: [String: Decimal], overspent: Decimal) {
        var carried: [String: Decimal] = [:]
        var overspent: Decimal = 0
        guard let start = budget.since.values.min(), start < month else { return ([:], 0) }
        var m = start
        while m < month {
            overspent = 0
            for (id, plan) in budget.plans {
                guard let since = budget.since[id], since <= m else { continue }
                let left = plan + (carried[id] ?? 0) - spent(id, in: m)
                carried[id] = max(left, 0)
                if left < 0 { overspent -= left }
            }
            m = m.next
        }
        return (carried, overspent)
    }

    public func budget(for month: Month) -> BudgetMonth {
        let spent = Dictionary(spend(byCategoryIn: month...month, everyday: false).map { ($0.category.id, $0.total) },
                               uniquingKeysWith: +)
        let income = self.income(byCategoryIn: month...month).reduce(Decimal(0)) { $0 + $1.total }
        let (carried, overspent) = carry(into: month)
        let groups: [BudgetGroupLine] = BudgetGroup.all.compactMap { g in
            let lines: [BudgetLine] = g.categoryIds.compactMap { id in
                guard let c = categories.category(id) else { return nil }
                let set = budget.plans[id]
                let guess = set == nil ? guessedPlan(id, before: month) : nil
                let s = spent[id] ?? 0, carry = carried[id] ?? 0
                guard set != nil || guess != nil || s != 0 || carry != 0 else { return nil }
                return BudgetLine(category: c, plan: set ?? guess ?? 0, guessed: set == nil, carried: carry, spent: s)
            }
            return lines.isEmpty ? nil : BudgetGroupLine(group: g, lines: lines)
        }
        return BudgetMonth(month: month, income: income, groups: groups, overspentBefore: overspent)
    }
}
