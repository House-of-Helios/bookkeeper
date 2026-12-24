import Foundation

public struct CoinGeckoPriceService: PriceService {
    private let fetcher: DataFetcher
    private let auth: CoinGeckoAuth

    public init(fetcher: DataFetcher = URLSessionFetcher(), auth: CoinGeckoAuth = CoinGeckoAuth()) {
        self.fetcher = fetcher
        self.auth = auth
    }

    private static func platform(forChainPrefix prefix: String) -> String? {
        switch prefix {
        case "ethereum": return "ethereum"
        case "arbitrum": return "arbitrum-one"
        case "base":     return "base"
        case "hyperliquid": return "hyperevm"
        default:         return nil
        }
    }

    public func prices(forKeys keys: [String]) async throws -> [String: Decimal] {
        guard !keys.isEmpty else { return [:] }

        var contractsByPlatform: [String: [String]] = [:]
        var keyForContract: [String: String] = [:]
        var ids: [String] = []
        var keyForID: [String: String] = [:]

        for key in keys {
            if key.hasPrefix("coingecko:") {
                let id = String(key.dropFirst("coingecko:".count))
                guard !id.isEmpty else { continue }
                ids.append(id); keyForID[id] = key
            } else if let colon = key.firstIndex(of: ":") {
                let prefix = String(key[..<colon])
                let contract = String(key[key.index(after: colon)...])
                guard let platform = Self.platform(forChainPrefix: prefix), !contract.isEmpty else { continue }
                contractsByPlatform[platform, default: []].append(contract)
                keyForContract["\(platform)|\(contract.lowercased())"] = key
            }
        }

        var result: [String: Decimal] = [:]

        for (platform, contracts) in contractsByPlatform {
            for batch in contracts.chunked(into: 40) {
                let joined = batch.joined(separator: ",")
                guard let url = URL(string:
                    "https://api.coingecko.com/api/v3/simple/token_price/\(platform)"
                    + "?contract_addresses=\(joined)&vs_currencies=usd"),
                    let map = try? await fetchUSD(url) else { continue }
                for (contractLower, usd) in map {
                    if let key = keyForContract["\(platform)|\(contractLower.lowercased())"] {
                        result[key] = usd
                    }
                }
            }
        }

        for batch in ids.chunked(into: 100) {
            let joined = batch.joined(separator: ",")
            guard let url = URL(string:
                "https://api.coingecko.com/api/v3/simple/price?ids=\(joined)&vs_currencies=usd"),
                let map = try? await fetchUSD(url) else { continue }
            for (id, usd) in map {
                if let key = keyForID[id] { result[key] = usd }
            }
        }

        return result
    }

    public func changes24h(forKeys keys: [String]) async throws -> [String: Double] {
        guard !keys.isEmpty else { return [:] }
        var contractsByPlatform: [String: [String]] = [:]
        var keyForContract: [String: String] = [:]
        var ids: [String] = []
        var keyForID: [String: String] = [:]
        for key in keys {
            if key.hasPrefix("coingecko:") {
                let id = String(key.dropFirst("coingecko:".count))
                guard !id.isEmpty else { continue }
                ids.append(id); keyForID[id] = key
            } else if let colon = key.firstIndex(of: ":") {
                let prefix = String(key[..<colon])
                let contract = String(key[key.index(after: colon)...])
                guard let platform = Self.platform(forChainPrefix: prefix), !contract.isEmpty else { continue }
                contractsByPlatform[platform, default: []].append(contract)
                keyForContract["\(platform)|\(contract.lowercased())"] = key
            }
        }
        var result: [String: Double] = [:]
        for (platform, contracts) in contractsByPlatform {
            for batch in contracts.chunked(into: 40) {
                let joined = batch.joined(separator: ",")
                guard let url = URL(string:
                    "https://api.coingecko.com/api/v3/simple/token_price/\(platform)"
                    + "?contract_addresses=\(joined)&vs_currencies=usd&include_24hr_change=true"),
                    let map = try? await fetchChange(url) else { continue }
                for (cLower, ch) in map where keyForContract["\(platform)|\(cLower.lowercased())"] != nil {
                    result[keyForContract["\(platform)|\(cLower.lowercased())"]!] = ch
                }
            }
        }
        for batch in ids.chunked(into: 100) {
            let joined = batch.joined(separator: ",")
            guard let url = URL(string:
                "https://api.coingecko.com/api/v3/simple/price?ids=\(joined)&vs_currencies=usd&include_24hr_change=true"),
                let map = try? await fetchChange(url) else { continue }
            for (id, ch) in map { if let key = keyForID[id] { result[key] = ch } }
        }
        return result
    }

    private func fetchChange(_ url: URL) async throws -> [String: Double] {
        await CoinGeckoLimiter.shared.pace()
        let data = try await fetcher.freshData(from: url, headers: auth.headers)
        let resp = try JSONDecoder().decode([String: Entry].self, from: data)
        var out: [String: Double] = [:]
        for (k, e) in resp { if let c = e.usd_24h_change { out[k] = c } }
        return out
    }

    private func fetchUSD(_ url: URL) async throws -> [String: Decimal] {
        await CoinGeckoLimiter.shared.pace()
        let data = try await fetcher.freshData(from: url, headers: auth.headers)
        let resp = try JSONDecoder().decode([String: Entry].self, from: data)
        var out: [String: Decimal] = [:]
        for (k, e) in resp { if let usd = e.usd { out[k] = usd } }
        return out
    }

    private struct Entry: Decodable {
        let usd: Decimal?
        let usd_24h_change: Double?
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map {
            Array(self[$0 ..< Swift.min($0 + size, count)])
        }
    }
}

public struct CompositePriceService: PriceService {
    private let primary: PriceService
    private let fallback: PriceService

    public init(primary: PriceService, fallback: PriceService) {
        self.primary = primary
        self.fallback = fallback
    }

    public func prices(forKeys keys: [String]) async throws -> [String: Decimal] {
        guard !keys.isEmpty else { return [:] }
        var out = (try? await primary.prices(forKeys: keys)) ?? [:]
        let missing = keys.filter { out[$0] == nil }
        if !missing.isEmpty, let fb = try? await fallback.prices(forKeys: missing) {
            for (k, v) in fb where out[k] == nil { out[k] = v }
        }
        return out
    }

    public func changes24h(forKeys keys: [String]) async throws -> [String: Double] {
        guard !keys.isEmpty else { return [:] }
        var out = (try? await primary.changes24h(forKeys: keys)) ?? [:]
        let missing = keys.filter { out[$0] == nil }
        if !missing.isEmpty, let fb = try? await fallback.changes24h(forKeys: missing) {
            for (k, v) in fb where out[k] == nil { out[k] = v }
        }
        return out
    }
}
