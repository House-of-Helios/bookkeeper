import Foundation

public struct Network: Hashable, Sendable, Identifiable {
    public let name: String
    public let chain: Chain?

    public var id: String { name }

    public init(name: String, chain: Chain? = nil) {
        self.name = name
        self.chain = chain
    }

    public static func of(_ token: Token) -> Network {
        if let chain = token.chain { return Network(name: chain.displayName, chain: chain) }
        if let named = token.manualNetwork, !named.isEmpty { return Network(name: named) }
        return .unknown
    }

    public static let unknown = Network(name: "Manual")

    public var badge: String { String(name.prefix(1)).uppercased() }

    public var colorHex: String { Self.brand[name] ?? Self.neutral }

    public var isNamed: Bool { Self.brand[name] != nil }

    public static let neutral = "#E8A06B"

    public static let choiceLimit = 4

    public static func collapsedChoices(from names: [String], selected: String,
                                        limit: Int = choiceLimit) -> [String] {
        guard names.count > limit + 1 else { return names }
        var head = Array(names.prefix(limit))
        if !head.contains(selected), names.contains(selected) { head.append(selected) }
        return head
    }

    static let brand: [String: String] = [
        "Ethereum":  "#7B83A8",
        "Arbitrum":  "#5BA4E8",
        "Base":      "#2A6BF0",
        "HyperEVM":  "#6BD6BF",
        "Monero":    "#F05E1C",
        "Optimism":  "#E8484A",
        "Polygon":   "#8247E5",
        "BNB Chain": "#F0B90B",
        "Avalanche": "#E84142",
        "Gnosis":    "#3E8F72",
        "Linea":     "#61C3DF",
        "Scroll":    "#D9A86C",
        "zkSync":    "#8C8DFC",
        "Blast":     "#D6D53B",
        "Mantle":    "#65B3AE",
        "Celo":      "#B9C74A",
        "Fantom":    "#4C86FF",
    ]
}
