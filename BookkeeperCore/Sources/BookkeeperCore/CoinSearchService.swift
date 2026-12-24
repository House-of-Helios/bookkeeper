import Foundation

public protocol CoinSearchService: Sendable {
    func coinId(forSymbol symbol: String) async -> String?

    func search(forSymbol symbol: String) async -> SearchHit

    func identity(platform: String, contract: String) async -> CoinIdentity?

    func deployments(forCoin id: String) async -> CoinDeployments?

    var answersDeployments: Bool { get }
}

public enum SearchHit: Sendable, Equatable {
    case id(String)
    case none
    case unreachable
}

public struct CoinDeployments: Sendable, Equatable {
    public let homePlatform: String?
    public let contracts: [String: String]

    public var platforms: [String] { contracts.keys.sorted() }

    public var homeContract: String? { homePlatform.flatMap { contracts[$0] } }

    public init(homePlatform: String?, contracts: [String: String]) {
        self.homePlatform = homePlatform
        self.contracts = contracts
    }
}

public struct CoinGeckoSearchService: CoinSearchService {
    public var answersDeployments: Bool { true }
    private let fetcher: DataFetcher
    private let auth: CoinGeckoAuth
    public init(fetcher: DataFetcher = URLSessionFetcher(), auth: CoinGeckoAuth = CoinGeckoAuth()) {
        self.fetcher = fetcher
        self.auth = auth
    }

    public func coinId(forSymbol symbol: String) async -> String? {
        if case .id(let id) = await search(forSymbol: symbol) { return id }
        return nil
    }

    public func search(forSymbol symbol: String) async -> SearchHit {
        let q = symbol.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty,
              let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.coingecko.com/api/v3/search?query=\(enc)")
        else { return .none }

        for attempt in 0..<4 {
            if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_200_000_000) }
            guard let data = try? await fetcher.data(from: url, headers: auth.headers),
                  let resp = try? JSONDecoder().decode(SearchResponse.self, from: data)
            else { continue }
            let exact = resp.coins.filter { $0.symbol.uppercased() == q.uppercased() }
            let pool = exact.isEmpty ? resp.coins : exact
            if let id = pool.min(by: { ($0.market_cap_rank ?? .max) < ($1.market_cap_rank ?? .max) })?.id {
                return .id(id)
            }
            return .none
        }
        return .unreachable
    }

    private struct SearchResponse: Decodable {
        let coins: [Coin]
        struct Coin: Decodable { let id: String; let symbol: String; let market_cap_rank: Int? }
    }
}

public struct CoinIdentity: Sendable, Equatable {
    public let id: String
    public let symbol: String
    public init(id: String, symbol: String) {
        self.id = id
        self.symbol = symbol
    }
}

public extension CoinSearchService {
    func identity(platform: String, contract: String) async -> CoinIdentity? { nil }
    func search(forSymbol symbol: String) async -> SearchHit {
        (await coinId(forSymbol: symbol)).map(SearchHit.id) ?? .none
    }
    func deployments(forCoin id: String) async -> CoinDeployments? { nil }
    var answersDeployments: Bool { false }
}

public extension CoinGeckoSearchService {

    static let platformIds: [String: String] = [
        "ethereum": "ethereum",
        "base":     "base",
        "arbitrum": "arbitrum-one",
        "optimism": "optimistic-ethereum",
        "polygon":  "polygon-pos",
        "bsc":      "binance-smart-chain",
        "avax":     "avalanche",
        "gnosis":   "xdai",
        "linea":    "linea",
        "scroll":   "scroll",
        "zksync":   "zksync",
        "blast":    "blast",
        "mantle":   "mantle",
        "celo":     "celo",
        "fantom":   "fantom",
        "hyperliquid": "hyperevm"
    ]

    func identity(platform: String, contract: String) async -> CoinIdentity? {
        guard let enc = contract.lowercased()
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.coingecko.com/api/v3/coins/\(platform)/contract/\(enc)")
        else { return nil }
        await CoinGeckoLimiter.shared.pace()
        guard let data = try? await fetcher.data(from: url, headers: auth.headers),
              let resp = try? JSONDecoder().decode(ContractResponse.self, from: data),
              !resp.id.isEmpty, !resp.symbol.isEmpty
        else { return nil }
        return CoinIdentity(id: resp.id, symbol: resp.symbol.uppercased())
    }

    private struct ContractResponse: Decodable {
        let id: String
        let symbol: String
    }

    func deployments(forCoin id: String) async -> CoinDeployments? {
        let urlStr = "https://api.coingecko.com/api/v3/coins/\(id)"
            + "?localization=false&tickers=false&market_data=false"
            + "&community_data=false&developer_data=false&sparkline=false"
        guard let url = URL(string: urlStr) else { return nil }
        var answer: CoinResponse?
        for attempt in 0..<4 where answer == nil {
            if attempt > 0 { try? await Task.sleep(nanoseconds: UInt64(attempt) * 1_200_000_000) }
            await CoinGeckoLimiter.shared.pace()
            if let data = try? await fetcher.data(from: url, headers: auth.headers) {
                answer = try? JSONDecoder().decode(CoinResponse.self, from: data)
            }
        }
        guard let resp = answer else { return nil }
        var contracts: [String: String] = [:]
        for (platform, address) in resp.platforms ?? [:] {
            guard let address, !address.isEmpty else { continue }
            contracts[platform] = address
        }
        return CoinDeployments(homePlatform: resp.asset_platform_id, contracts: contracts)
    }

    private struct CoinResponse: Decodable {
        let asset_platform_id: String?
        let platforms: [String: String?]?
    }
}
