import Foundation

public enum Money {

    public static func amount(from text: String) -> Decimal? {
        var s = text.trimmingCharacters(in: .whitespaces)
        s.removeAll { ",_$'\u{00A0}\u{2009}\u{202F}".contains($0) || $0 == " " }
        guard !s.isEmpty else { return nil }

        var body = Substring(s)
        if body.first == "-" { body = body.dropFirst() }
        guard !body.isEmpty,
              body.allSatisfy({ $0.isNumber || $0 == "." }),
              body.filter({ $0 == "." }).count <= 1,
              body.contains(where: { $0.isNumber })
        else { return nil }

        return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }

    public static func expression(from text: String) -> Decimal? {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { return nil }

        var total: Decimal?
        var term = ""
        var sign: Decimal = 1
        var first = true

        for ch in s {
            if (ch == "+" || ch == "-"), !term.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let v = amount(from: term) else { return nil }
                total = (total ?? 0) + sign * v
                sign = (ch == "+") ? 1 : -1
                term = ""
                first = false
            } else if ch == "-" , first, term.isEmpty {
                term.append(ch)
            } else {
                term.append(ch)
            }
        }
        guard let v = amount(from: term) else { return nil }
        return (total ?? 0) + sign * v
    }

    public static func usd(_ value: Decimal) -> String {
        let d = NSDecimalNumber(decimal: value).doubleValue
        if d == 0 { return "$0.00" }
        if abs(d) < 0.01 { return d > 0 ? "<$0.01" : ">-$0.01" }
        if abs(d) >= 1_000_000 {
            return "$" + d.formatted(.number.notation(.compactName).precision(.fractionLength(1)))
        }
        return d.formatted(.currency(code: "USD").precision(.fractionLength(2)))
    }

    public static func price(_ value: Decimal) -> String {
        let p = NSDecimalNumber(decimal: value).doubleValue
        guard p > 0 else { return "—" }
        if p >= 0.1 { return p.formatted(.currency(code: "USD").precision(.fractionLength(2))) }
        if p >= 0.0001 { return p.formatted(.currency(code: "USD").precision(.fractionLength(2...4))) }
        return subscriptPrice(p)
    }

    private static func subscriptPrice(_ p: Double) -> String {
        let exp = Int(floor(log10(p)))
        let zeros = -exp - 1
        let scaled = p / pow(10, Double(exp))
        let sig = Int((scaled * 100).rounded())
        let subs = String(String(zeros).map(Self.subDigit))
        return "$0.0\(subs)\(sig)"
    }
    private static func subDigit(_ c: Character) -> Character {
        let map: [Character: Character] = ["0":"₀","1":"₁","2":"₂","3":"₃","4":"₄",
                                           "5":"₅","6":"₆","7":"₇","8":"₈","9":"₉"]
        return map[c] ?? c
    }
}
