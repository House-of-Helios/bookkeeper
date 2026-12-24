import Foundation

public enum TokenIcon {

    public static func chainId(_ chain: Chain) -> Int {
        switch chain {
        case .ethereum: return 1
        case .arbitrum: return 42161
        case .base:     return 8453
        }
    }

    public static let nativeAddress = "0x0000000000000000000000000000000000000000"

    public static func url(chain: Chain, contract: String, size: Int = 64) -> URL? {
        let addr = contract == "native" ? nativeAddress : contract.lowercased()
        return URL(string: "https://token-icons.llamao.fi/icons/tokens/\(chainId(chain))/\(addr)?h=\(size)&w=\(size)")
    }

    public static func url(for token: Token, size: Int = 64) -> URL? {
        guard let chain = token.chain, let ca = token.contractAddress else { return nil }
        return url(chain: chain, contract: ca, size: size)
    }
}

public struct CoinGeckoIconService: Sendable {
    private let fetcher: DataFetcher
    private let auth: CoinGeckoAuth

    public init(fetcher: DataFetcher = URLSessionFetcher(), auth: CoinGeckoAuth = CoinGeckoAuth()) {
        self.fetcher = fetcher
        self.auth = auth
    }

    public func iconURL(coingeckoId: String) async -> URL? {
        let urlStr = "https://api.coingecko.com/api/v3/coins/\(coingeckoId)"
            + "?localization=false&tickers=false&market_data=false"
            + "&community_data=false&developer_data=false&sparkline=false"
        guard let url = URL(string: urlStr) else { return nil }
        await CoinGeckoLimiter.shared.pace()
        guard let data = try? await fetcher.data(from: url, headers: auth.headers),
              let resp = try? JSONDecoder().decode(CoinGeckoResponse.self, from: data)
        else { return nil }
        return resp.image?.large.flatMap { URL(string: $0) }
    }

    private struct CoinGeckoResponse: Decodable {
        let image: ImageURLs?
        struct ImageURLs: Decodable { let large: String? }
    }
}
