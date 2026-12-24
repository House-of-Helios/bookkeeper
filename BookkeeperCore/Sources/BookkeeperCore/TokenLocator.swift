import Foundation

public struct TokenLocator: Sendable {
    private let fetcher: DataFetcher
    private let search: CoinSearchService

    public init(fetcher: DataFetcher = URLSessionFetcher(),
                search: CoinSearchService = CoinGeckoSearchService()) {
        self.fetcher = fetcher
        self.search = search
    }

    public struct Found: Sendable, Equatable {
        public let symbol: String
        public let decimals: Int
        public let price: Decimal
        public let confidence: Double
        public let networkName: String
        public let network: String?
        public let contract: String?
        public let coingeckoId: String?
        public let availableNetworks: [String]

        public var isOnChain: Bool { contract != nil }
        public var needsNetworkChoice: Bool { availableNetworks.count > 1 }
    }

    public static let chains: [(key: String, name: String, chainId: Int)] = [
        ("ethereum", "Ethereum", 1),
        ("base",     "Base",     8453),
        ("arbitrum", "Arbitrum", 42161),
        ("optimism", "Optimism", 10),
        ("polygon",  "Polygon",  137),
        ("bsc",      "BNB Chain", 56),
        ("avax",     "Avalanche", 43114),
        ("gnosis",   "Gnosis",   100),
        ("linea",    "Linea",    59144),
        ("scroll",   "Scroll",   534352),
        ("zksync",   "zkSync",   324),
        ("blast",    "Blast",    81457),
        ("mantle",   "Mantle",   5000),
        ("celo",     "Celo",     42220),
        ("fantom",   "Fantom",   250),
        ("hyperliquid", "HyperEVM", 999)
    ]

    public static func displayName(forNetwork key: String) -> String {
        chains.first { $0.key == key }?.name ?? key.capitalized
    }

    public static func chainId(forNetwork key: String) -> Int? {
        chains.first { $0.key == key }?.chainId
    }

    public static func networkKey(forDisplayName name: String) -> String? {
        chains.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.key
    }

    public static let nativeNetworks: [String: [String]] = [
        "ethereum": ["Ethereum", "Arbitrum", "Base"],
        "hyperliquid": ["HyperEVM", "Hyperliquid"]
    ]

    public static func looksLikeContract(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.count == 42 && t.lowercased().hasPrefix("0x")
            && t.dropFirst(2).allSatisfy { $0.isHexDigit }
    }

    public enum Outcome: Sendable, Equatable {
        case found(Found)
        case notFound
        case unreachable

        public var found: Found? { if case .found(let f) = self { return f } else { return nil } }
    }

    public func find(_ input: String) async -> Found? { await lookup(input).found }

    public func lookup(_ input: String) async -> Outcome {
        let text = input.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .notFound }
        return Self.looksLikeContract(text)
            ? await findContract(text.lowercased())
            : await findCoin(text)
    }

    private func findContract(_ contract: String) async -> Outcome {
        let keys = Self.chains.map { "\($0.key):\(contract)" }
        let joined = keys.joined(separator: ",")
        guard let url = URL(string: "https://coins.llama.fi/prices/current/\(joined)") else { return .notFound }
        guard let data = try? await fetcher.freshData(from: url, headers: [:]) else { return .unreachable }
        guard let resp = try? JSONDecoder().decode(PriceLookupResponse.self, from: data) else { return .notFound }

        var best: (rank: Int, key: String, coin: PriceLookupResponse.Coin)?
        for (rank, chain) in Self.chains.enumerated() {
            guard let coin = resp.coins["\(chain.key):\(contract)"] else { continue }
            let better = best.map { current in
                (coin.confidence ?? 0) > (current.coin.confidence ?? 0)
            } ?? true
            if better { best = (rank, chain.key, coin) }
        }
        guard let hit = best, let symbol = hit.coin.symbol else { return .notFound }

        var identity: CoinIdentity?
        if let platform = Self.platform(forNetwork: hit.key) {
            identity = await search.identity(platform: platform, contract: contract)
        }

        return .found(Found(symbol: Self.preferredSpelling(onChain: symbol, registered: identity?.symbol),
                     decimals: hit.coin.decimals ?? 18,
                     price: hit.coin.price,
                     confidence: hit.coin.confidence ?? 0,
                     networkName: Self.displayName(forNetwork: hit.key),
                     network: hit.key,
                     contract: contract,
                     coingeckoId: identity?.id,
                     availableNetworks: []))
    }

    private static func platform(forNetwork key: String) -> String? {
        CoinGeckoSearchService.platformIds[key]
    }

    static func networkKey(forPlatform platform: String) -> String? {
        CoinGeckoSearchService.platformIds.first { $0.value == platform }?.key
    }

    static func preferredSpelling(onChain: String?, registered: String?) -> String {
        guard let registered, !registered.isEmpty else { return onChain ?? "" }
        guard let onChain, !onChain.isEmpty else { return registered }
        return onChain.caseInsensitiveCompare(registered) == .orderedSame ? onChain : registered
    }

    public func priced(contract: String, onNetwork key: String) async -> Found? {
        let lookup = "\(key):\(contract.lowercased())"
        guard let url = URL(string: "https://coins.llama.fi/prices/current/\(lookup)"),
              let data = try? await fetcher.freshData(from: url, headers: [:]),
              let resp = try? JSONDecoder().decode(PriceLookupResponse.self, from: data),
              let coin = resp.coins[lookup], let symbol = coin.symbol
        else { return nil }
        return Found(symbol: symbol,
                     decimals: coin.decimals ?? 18,
                     price: coin.price,
                     confidence: coin.confidence ?? 0,
                     networkName: Self.displayName(forNetwork: key),
                     network: key,
                     contract: contract.lowercased(),
                     coingeckoId: nil,
                     availableNetworks: [])
    }

    private func findCoin(_ text: String) async -> Outcome {
        let id: String
        switch await search.search(forSymbol: text) {
        case .id(let found): id = found
        case .none: return .notFound
        case .unreachable: return .unreachable
        }
        let key = "coingecko:\(id)"
        guard let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://coins.llama.fi/prices/current/\(encoded)") else { return .notFound }
        guard let data = try? await fetcher.freshData(from: url, headers: [:]) else { return .unreachable }
        guard let resp = try? JSONDecoder().decode(PriceLookupResponse.self, from: data),
              let coin = resp.coins[key]
        else { return .notFound }
        let deployments = await search.deployments(forCoin: id)
        if deployments == nil, Self.nativeNetworks[id] == nil, search.answersDeployments { return .unreachable }
        var onChainSpelling: String?
        if let contract = deployments?.homeContract,
           let platform = deployments?.homePlatform,
           let key = Self.networkKey(forPlatform: platform) {
            onChainSpelling = await priced(contract: contract, onNetwork: key)?.symbol
        }
        let symbol = Self.preferredSpelling(onChain: onChainSpelling,
                                            registered: coin.symbol ?? text.uppercased())
        let choices = Self.networks(forCoin: id, deployments: deployments)
        return .found(Found(symbol: symbol,
                     decimals: coin.decimals ?? 0,
                     price: coin.price,
                     confidence: coin.confidence ?? 0,
                     networkName: choices.first ?? Self.prettyNetwork(fromCoinId: id),
                     network: nil,
                     contract: nil,
                     coingeckoId: id,
                     availableNetworks: choices.count > 1 ? choices : []))
    }

    private static func networks(forCoin id: String, deployments: CoinDeployments?) -> [String] {
        if let native = nativeNetworks[id] { return native }
        guard let found = deployments, let home = found.homePlatform else { return [] }

        var names: [String] = []
        for platform in [home] + found.platforms where !names.contains(name(forPlatform: platform)) {
            names.append(name(forPlatform: platform))
        }
        let head = names.first
        return names.enumerated()
            .sorted { a, b in
                if a.element == head { return true }
                if b.element == head { return false }
                let ka = Network(name: a.element).isNamed, kb = Network(name: b.element).isNamed
                return ka == kb ? a.offset < b.offset : ka
            }
            .map(\.element)
    }

    static func name(forPlatform platform: String) -> String {
        if let key = CoinGeckoSearchService.platformIds.first(where: { $0.value == platform })?.key {
            return displayName(forNetwork: key)
        }
        return prettyNetwork(fromCoinId: platform)
    }

    static func prettyNetwork(fromCoinId id: String) -> String {
        id.split(separator: "-")
          .map { $0.prefix(1).uppercased() + $0.dropFirst() }
          .joined(separator: " ")
    }
}

private struct PriceLookupResponse: Decodable {
    let coins: [String: Coin]
    struct Coin: Decodable {
        let price: Decimal
        let symbol: String?
        let decimals: Int?
        let confidence: Double?
    }
}
