import SwiftUI
import BookkeeperCore

@MainActor
enum NetworkTint {
    static let coinIds: [String: String] = [
        "Ethereum": "ethereum", "Linea": "linea", "Scroll": "scroll", "Blast": "blast", "zkSync": "zksync",
        "Arbitrum": "arbitrum", "Optimism": "optimism", "HyperEVM": "hyperliquid",
        "Polygon": "polygon-ecosystem-token", "BNB Chain": "binancecoin", "Avalanche": "avalanche-2",
        "Gnosis": "gnosis", "Mantle": "mantle", "Celo": "celo", "Fantom": "fantom",
        "Monero": "monero", "Bitcoin": "bitcoin", "Solana": "solana", "Litecoin": "litecoin",
        "Cardano": "cardano", "Tron": "tron", "Polkadot": "polkadot", "Cosmos": "cosmos",
        "Stellar": "stellar", "Near": "near", "Sui": "sui", "Aptos": "aptos", "Zcash": "zcash",
        "Dogecoin": "dogecoin", "Kaspa": "kaspa", "Siacoin": "siacoin", "Bitcoin Cash": "bitcoin-cash",
    ]

    nonisolated private static let symbols: [String: String] = [
        "ethereum": "ETH", "arbitrum": "ARB", "optimism": "OP", "hyperliquid": "HYPE",
        "polygon-ecosystem-token": "POL", "binancecoin": "BNB", "avalanche-2": "AVAX", "gnosis": "GNO",
        "mantle": "MNT", "celo": "CELO", "fantom": "FTM", "monero": "XMR", "bitcoin": "BTC",
        "solana": "SOL", "litecoin": "LTC", "cardano": "ADA", "tron": "TRX", "polkadot": "DOT",
        "cosmos": "ATOM", "stellar": "XLM", "near": "NEAR", "sui": "SUI", "aptos": "APT", "zcash": "ZEC",
        "dogecoin": "DOGE", "kaspa": "KAS", "siacoin": "SC", "bitcoin-cash": "BCH",
        "linea": "LINEA", "scroll": "SCR", "blast": "BLAST", "zksync": "ZK",
    ]

    static func coin(for n: Network, among tokens: [Token] = []) -> Token? {
        let id = coinIds[n.name] ?? n.name.lowercased().replacingOccurrences(of: " ", with: "-")
        if let held = tokens.first(where: { $0.coingeckoId == id && $0.contractAddress == nil }) { return held }
        guard coinIds[n.name] != nil else { return nil }
        return Token(symbol: symbols[id] ?? id.uppercased(), name: n.name, decimals: 18,
                     chain: id == "ethereum" ? .ethereum : nil, contractAddress: nil,
                     coingeckoId: id, kind: .other, colorHex: n.colorHex)
    }

    static func hex(_ n: Network, among tokens: [Token] = []) -> String {
        let c = coin(for: n, among: tokens).map { IconCache.shared.tintRGB(for: $0) }
            ?? IconCache.shared.tintRGB(forNetwork: n)
        guard let c else { return n.colorHex }
        return String(format: "#%02X%02X%02X", Int(c.r * 255), Int(c.g * 255), Int(c.b * 255))
    }

    static func tokenless(_ networks: [Network]) -> [Network] { networks.filter { coin(for: $0) == nil } }

    nonisolated static func coinId(forSymbol symbol: String) -> String? {
        symbols.first { $0.value == symbol.uppercased() }?.key
    }

    static func coins(for networks: [Network]) -> [Token] { networks.compactMap { coin(for: $0) } }
}

struct NetworkMark: View {
    let network: Network
    var among: [Token] = []
    var size: CGFloat
    var body: some View {
        if let coin = NetworkTint.coin(for: network, among: among) {
            TokenGlyph(token: coin, size: size)
        } else if let img = IconCache.shared.image(forNetwork: network) {
            Image(nsImage: img).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size).clipShape(Circle())
        } else {
            Letter(name: network.name, hex: NetworkTint.hex(network), size: size)
        }
    }
}
