import Foundation

public struct ImportRecipe: Codable, Hashable, Identifiable, Sendable {

    public enum Amount: Codable, Hashable, Sendable {
        case signed(column: Int, moneyOutIsNegative: Bool)
        case split(debitColumn: Int, creditColumn: Int)
    }

    public var id: String
    public var name: String
    public var headerFingerprint: [String]?
    public var columnCount: Int?
    public var skipRowsUntilHeader: Bool
    public var dateColumn: Int
    public var dateFormat: String
    public var descriptionColumn: Int
    public var amount: Amount
    public var bankCategoryColumn: Int?
    public var bankMerchantColumn: Int?
    public var bankTypeColumn: Int?
    public var cardColumn: Int?

    public init(id: String, name: String, headerFingerprint: [String]? = nil, columnCount: Int? = nil,
                skipRowsUntilHeader: Bool = false, dateColumn: Int, dateFormat: String,
                descriptionColumn: Int, amount: Amount, bankCategoryColumn: Int? = nil,
                bankMerchantColumn: Int? = nil, bankTypeColumn: Int? = nil, cardColumn: Int? = nil) {
        self.id = id; self.name = name
        self.headerFingerprint = headerFingerprint; self.columnCount = columnCount
        self.skipRowsUntilHeader = skipRowsUntilHeader
        self.dateColumn = dateColumn; self.dateFormat = dateFormat
        self.descriptionColumn = descriptionColumn; self.amount = amount
        self.bankCategoryColumn = bankCategoryColumn; self.bankMerchantColumn = bankMerchantColumn
        self.bankTypeColumn = bankTypeColumn; self.cardColumn = cardColumn
    }

    public static func normalise(_ header: [String]) -> [String] {
        var cells = header.map {
            $0.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        while cells.last?.isEmpty == true { cells.removeLast() }
        return cells
    }

    public func headerIndex(in rows: [[String]]) -> Int? {
        if let fingerprint = headerFingerprint {
            let want = Self.normalise(fingerprint)
            let scan = skipRowsUntilHeader ? min(rows.count, RecipeMatcher.preambleScan) : min(rows.count, 1)
            return (0..<scan).first { Self.normalise(rows[$0]) == want }
        }
        guard let count = columnCount,
              let first = rows.first(where: { !Self.isBlank($0) }),
              first.count == count, parseRow(first) != nil else { return nil }
        return -1
    }

    public func parse(text: String) -> ParsedFile { parse(rows: CSV.parse(text)) }

    public func parse(rows: [[String]]) -> ParsedFile {
        let start = (headerIndex(in: rows) ?? (headerFingerprint == nil ? -1 : 0)) + 1
        var parsed: [ParsedRow] = [], skipped: [Int] = []
        for i in start..<max(start, rows.count) where !Self.isBlank(rows[i]) {
            if var row = parseRow(rows[i]) { row.line = i; parsed.append(row) } else { skipped.append(i) }
        }
        return ParsedFile(rows: parsed, skipped: skipped)
    }

    public func parseRow(_ cells: [String]) -> ParsedRow? {
        func cell(_ i: Int?) -> String? {
            guard let i, i >= 0, i < cells.count else { return nil }
            let v = cells[i].trimmingCharacters(in: .whitespacesAndNewlines)
            return v.isEmpty ? nil : v
        }
        guard let dateText = cell(dateColumn), let day = Day.parse(dateText, format: dateFormat),
              let description = cell(descriptionColumn) else { return nil }
        let value: Decimal
        switch amount {
        case let .signed(column, moneyOutIsNegative):
            guard let a = cell(column).flatMap(BankAmount.parse) else { return nil }
            value = moneyOutIsNegative ? a : -a
        case let .split(debit, credit):
            if let d = cell(debit).flatMap(BankAmount.parse), d != 0 { value = -abs(d) }
            else if let c = cell(credit).flatMap(BankAmount.parse) { value = abs(c) }
            else { return nil }
        }
        return ParsedRow(date: day, amount: value, description: description,
                         bankMerchant: cell(bankMerchantColumn), bankCategory: cell(bankCategoryColumn),
                         bankType: cell(bankTypeColumn), card: cell(cardColumn).flatMap(Self.lastFour))
    }

    static func lastFour(_ cell: String) -> String? {
        let digits = cell.filter(\.isASCII).filter(\.isNumber)
        return digits.count >= 4 ? String(digits.suffix(4)) : nil
    }

    static func isBlank(_ row: [String]) -> Bool {
        row.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
    }
}

public struct ParsedRow: Equatable, Sendable {
    public var date: Day
    public var amount: Decimal
    public var description: String
    public var bankMerchant: String?
    public var bankCategory: String?
    public var bankType: String?
    public var card: String?
    public var line: Int = 0
}

public struct ParsedFile: Equatable, Sendable {
    public var rows: [ParsedRow]
    public var skipped: [Int]
}

public enum RecipeMatcher {
    public static let preambleScan = 10

    public static func match(_ text: String,
                             among recipes: [ImportRecipe] = BuiltInRecipes.all) -> ImportRecipe? {
        match(rows: CSV.parse(text), among: recipes)
    }

    public static func match(rows: [[String]], among recipes: [ImportRecipe]) -> ImportRecipe? {
        let ordered = recipes.filter { $0.headerFingerprint != nil } + recipes.filter { $0.headerFingerprint == nil }
        return ordered.first { $0.headerIndex(in: rows) != nil }
    }
}

public struct ColumnPreview: Equatable, Sendable {
    public let rows: [[String]]
    public let columnCount: Int

    public init(text: String, limit: Int = 5) {
        rows = Array(CSV.parse(text).filter { !ImportRecipe.isBlank($0) }.prefix(limit))
        columnCount = rows.map(\.count).max() ?? 0
    }

    public var header: [String]? { firstRowLooksLikeHeader ? rows.first : nil }

    public var firstRowLooksLikeHeader: Bool {
        guard let first = rows.first else { return false }
        let hasNumber = first.contains { BankAmount.parse($0) != nil }
        let hasDate = first.contains { cell in
            ["MM/dd/yyyy", "yyyy-MM-dd", "dd.MM.yyyy"].contains { Day.parse(cell, format: $0) != nil }
        }
        return !hasNumber && !hasDate
    }

    public func apply(_ mapping: ImportRecipe) -> [ParsedRow?] {
        let headerAt = mapping.headerIndex(in: rows)
        return rows.indices.map { i in i == headerAt ? nil : mapping.parseRow(rows[i]) }
    }
}
