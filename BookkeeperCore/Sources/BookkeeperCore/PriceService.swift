import Foundation

public protocol PriceService: Sendable {
    func prices(forKeys keys: [String]) async throws -> [String: Decimal]

    func changes24h(forKeys keys: [String]) async throws -> [String: Double]
}

public extension PriceService {
    func changes24h(forKeys keys: [String]) async throws -> [String: Double] { [:] }
}

public struct DefiLlamaPriceService: PriceService {
    private let fetcher: DataFetcher

    public init(fetcher: DataFetcher = URLSessionFetcher()) {
        self.fetcher = fetcher
    }

    public func prices(forKeys keys: [String]) async throws -> [String: Decimal] {
        try await batched(keys, path: "prices/current") { data in
            let resp = try JSONDecoder().decode(PriceResponse.self, from: data)
            return resp.coins.mapValues { $0.price }
        }
    }

    public func changes24h(forKeys keys: [String]) async throws -> [String: Double] {
        try await batched(keys, path: "percentage") { data in
            try JSONDecoder().decode(ChangeResponse.self, from: data).coins
        }
    }

    public func resolve(chain: Chain, contract: String) async -> ResolvedToken? {
        let key = Self.llamaKey(chain: chain, contract: contract)
        guard let encoded = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://coins.llama.fi/prices/current/\(encoded)"),
              let data = try? await fetcher.freshData(from: url, headers: [:]),
              let resp = try? JSONDecoder().decode(PriceResponse.self, from: data),
              let coin = resp.coins[key], let symbol = coin.symbol
        else { return nil }
        return ResolvedToken(symbol: symbol, decimals: coin.decimals ?? 18,
                             price: coin.price, confidence: coin.confidence ?? 0)
    }

    public struct ResolvedToken: Sendable, Equatable {
        public let symbol: String
        public let decimals: Int
        public let price: Decimal
        public let confidence: Double
    }

    private func batched<V>(_ keys: [String], path: String,
                            decode: @Sendable (Data) throws -> [String: V]) async throws -> [String: V] {
        guard !keys.isEmpty else { return [:] }
        var result: [String: V] = [:]
        for batch in keys.chunked(into: 50) {
            let joined = batch.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }
                              .joined(separator: ",")
            guard let url = URL(string: "https://coins.llama.fi/\(path)/\(joined)"),
                  let data = try? await fetcher.freshData(from: url, headers: [:]),
                  let map = try? decode(data)
            else { continue }
            for (key, value) in map { result[key] = value }
        }
        return result
    }

    public static func llamaKey(chain: Chain, contract: String) -> String {
        "\(llamaChainName(chain)):\(contract)"
    }

    public static func llamaChainKey(_ chain: Chain) -> String { llamaChainName(chain) }

    private static func llamaChainName(_ chain: Chain) -> String {
        switch chain {
        case .ethereum: return "ethereum"
        case .arbitrum: return "arbitrum"
        case .base:     return "base"
        }
    }
}

private struct PriceResponse: Decodable {
    let coins: [String: CoinPrice]

    struct CoinPrice: Decodable {
        let price: Decimal
        let symbol: String?
        let decimals: Int?
        let confidence: Double?
    }
}

private struct ChangeResponse: Decodable {
    let coins: [String: Double]
}
