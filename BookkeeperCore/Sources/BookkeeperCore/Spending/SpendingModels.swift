import Foundation

public struct BankAccount: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var recipeId: String?
    public var colorHex: String
    public var card: String?
    public var otherCards: [String]?

    public init(id: String = UUID().uuidString, name: String, recipeId: String? = nil, colorHex: String,
                card: String? = nil) {
        self.id = id; self.name = name; self.recipeId = recipeId; self.colorHex = colorHex; self.card = card
    }

    public func holds(card c: String) -> Bool { card == c || (otherCards ?? []).contains(c) }
}

public enum TransactionKind: String, Codable, Hashable, Sendable, CaseIterable {
    case spend, income, transfer
}

public struct TransactionOverride: Codable, Hashable, Sendable {
    public var name: String?
    public var categoryId: String?
    public var kind: TransactionKind?

    public init(name: String? = nil, categoryId: String? = nil, kind: TransactionKind? = nil) {
        self.name = name; self.categoryId = categoryId; self.kind = kind
    }

    public var isEmpty: Bool { name == nil && categoryId == nil && kind == nil }
}

public struct BankTransaction: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var accountId: String
    public var date: Day
    public var amount: Decimal
    public var rawDescription: String
    public var bankMerchant: String?
    public var bankCategory: String?
    public var bankType: String?
    public var importId: String
    public var kind: TransactionKind
    public var categoryId: String?
    public var merchantName: String?
    public var ruleCategoryId: String?
    public var ruleKind: TransactionKind?
    public var override: TransactionOverride?
    public var reviewed: Bool
    public var toReview: Bool

    public init(id: String, accountId: String, date: Day, amount: Decimal, rawDescription: String,
                bankMerchant: String? = nil, bankCategory: String? = nil, bankType: String? = nil,
                importId: String, kind: TransactionKind, categoryId: String? = nil,
                merchantName: String? = nil, ruleCategoryId: String? = nil, ruleKind: TransactionKind? = nil,
                override: TransactionOverride? = nil, reviewed: Bool = true, toReview: Bool = false) {
        self.id = id; self.accountId = accountId; self.date = date; self.amount = amount
        self.rawDescription = rawDescription; self.bankMerchant = bankMerchant
        self.bankCategory = bankCategory; self.bankType = bankType; self.importId = importId
        self.kind = kind; self.categoryId = categoryId; self.merchantName = merchantName
        self.ruleCategoryId = ruleCategoryId; self.ruleKind = ruleKind
        self.override = override; self.reviewed = reviewed; self.toReview = toReview
    }

    public var effectiveKind: TransactionKind { override?.kind ?? ruleKind ?? kind }

    public var effectiveCategoryId: String {
        let income = effectiveKind == .income
        func fits(_ id: String?) -> String? { id.flatMap { CategoryBook.isIncomeId($0) == income ? $0 : nil } }
        return fits(override?.categoryId) ?? fits(ruleCategoryId) ?? fits(categoryId)
            ?? (income ? CategoryBook.incomeFallbackId : CategoryBook.fallbackId)
    }

    public var needsReview: Bool { !reviewed || toReview }

    public var displayName: String {
        override?.name ?? merchantName ?? bankMerchant ?? rawDescription
    }

    public var spendAmount: Decimal { effectiveKind == .spend ? -amount : 0 }

    private enum CodingKeys: String, CodingKey {
        case id, accountId, date, amount, rawDescription, bankMerchant, bankCategory, bankType
        case importId, kind, categoryId, merchantName, ruleCategoryId, ruleKind, override, reviewed, toReview
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let text = try c.decode(String.self, forKey: .amount)
        guard let amount = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) else {
            throw DecodingError.dataCorruptedError(forKey: .amount, in: c, debugDescription: "amount \(text)")
        }
        self.init(id: try c.decode(String.self, forKey: .id),
                  accountId: try c.decode(String.self, forKey: .accountId),
                  date: try c.decode(Day.self, forKey: .date),
                  amount: amount,
                  rawDescription: try c.decode(String.self, forKey: .rawDescription),
                  bankMerchant: try c.decodeIfPresent(String.self, forKey: .bankMerchant),
                  bankCategory: try c.decodeIfPresent(String.self, forKey: .bankCategory),
                  bankType: try c.decodeIfPresent(String.self, forKey: .bankType),
                  importId: try c.decode(String.self, forKey: .importId),
                  kind: try c.decode(TransactionKind.self, forKey: .kind),
                  categoryId: try c.decodeIfPresent(String.self, forKey: .categoryId),
                  merchantName: try c.decodeIfPresent(String.self, forKey: .merchantName),
                  ruleCategoryId: try c.decodeIfPresent(String.self, forKey: .ruleCategoryId),
                  ruleKind: try c.decodeIfPresent(TransactionKind.self, forKey: .ruleKind),
                  override: try c.decodeIfPresent(TransactionOverride.self, forKey: .override),
                  reviewed: try c.decodeIfPresent(Bool.self, forKey: .reviewed) ?? true,
                  toReview: try c.decodeIfPresent(Bool.self, forKey: .toReview) ?? false)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(accountId, forKey: .accountId)
        try c.encode(date, forKey: .date)
        try c.encode("\(amount)", forKey: .amount)
        try c.encode(rawDescription, forKey: .rawDescription)
        try c.encodeIfPresent(bankMerchant, forKey: .bankMerchant)
        try c.encodeIfPresent(bankCategory, forKey: .bankCategory)
        try c.encodeIfPresent(bankType, forKey: .bankType)
        try c.encode(importId, forKey: .importId)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(categoryId, forKey: .categoryId)
        try c.encodeIfPresent(merchantName, forKey: .merchantName)
        try c.encodeIfPresent(ruleCategoryId, forKey: .ruleCategoryId)
        try c.encodeIfPresent(ruleKind, forKey: .ruleKind)
        try c.encodeIfPresent(override, forKey: .override)
        try c.encode(reviewed, forKey: .reviewed)
        if toReview { try c.encode(toReview, forKey: .toReview) }
    }
}

public struct TransactionEdit: Hashable, Sendable {
    public var name: String?
    public var categoryId: String?
    public var kind: TransactionKind?

    public init(name: String? = nil, categoryId: String? = nil, kind: TransactionKind? = nil) {
        self.name = name; self.categoryId = categoryId; self.kind = kind
    }
}

public enum EditScope: Hashable, Sendable {
    case justThisOne
    case allLikeThis(pattern: String, match: MerchantRule.Match, unticked: Set<String>,
                     direction: MerchantRule.Direction? = nil)
}

public struct EditPreview: Hashable, Sendable {
    public var transaction: BankTransaction
    public var core: String
    public var suggestedName: String
    public var match: MerchantRule.Match
    public var likeThis: [BankTransaction]
    public var direction: MerchantRule.Direction? = nil
}

public struct ImportRecord: Codable, Hashable, Sendable {
    public var importId: String
    public var fileName: String?
    public var accountId: String
    public var recipeId: String
    public var importedAt: Date
    public var added: Int
    public var alreadyHere: Int
    public var toReview: Int
    public var skipped: Int
    public var card: String?

    public init(importId: String, fileName: String?, accountId: String, recipeId: String, importedAt: Date,
                added: Int, alreadyHere: Int, toReview: Int, skipped: Int, card: String? = nil) {
        self.importId = importId; self.fileName = fileName; self.accountId = accountId; self.card = card
        self.recipeId = recipeId
        self.importedAt = Date(timeIntervalSince1970: importedAt.timeIntervalSince1970.rounded(.down))
        self.added = added; self.alreadyHere = alreadyHere; self.toReview = toReview; self.skipped = skipped
    }
}
