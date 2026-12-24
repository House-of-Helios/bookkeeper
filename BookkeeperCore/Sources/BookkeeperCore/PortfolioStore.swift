import Foundation
import Observation

@Observable
public final class PortfolioStore {
    public var wallets: [Wallet]
    private var holdings: [Holding]
    private var prices: [String: PriceState]

    @ObservationIgnored private let secret: SecretStore
    @ObservationIgnored private let priceService: PriceService
    @ObservationIgnored private let searchService: CoinSearchService
    @ObservationIgnored private let locator: TokenLocator
    @ObservationIgnored private let historicalPriceService = HistoricalPriceService()
    @ObservationIgnored private let priceHistoryCache: PriceHistoryCache
    @ObservationIgnored private let history: HistoryStore
    public var isLoading = false
    public var lastError: String?
    public var lastUpdated: Date?

    public private(set) var hiddenIDs: Set<String> = []

    public var change24h: [String: Double] = [:]

    public var portfolio24hChange: Double? {
        var now = 0.0, prior = 0.0
        for h in visiblePricedRows {
            guard let v = h.usdValue, let c = change24h[h.token.id] else { continue }
            let val = NSDecimalNumber(decimal: v).doubleValue
            now += val
            prior += val / (1 + c / 100)
        }
        guard prior > 0 else { return nil }
        return (now - prior) / prior * 100
    }

    public init(wallets: [Wallet], holdings: [Holding], prices: [String: PriceState],
                secret: SecretStore = SecretStore(),
                priceService: PriceService = CompositePriceService(
                    primary: DefiLlamaPriceService(), fallback: CoinGeckoPriceService()),
                searchService: CoinSearchService = CoinGeckoSearchService(),
                locator: TokenLocator? = nil,
                history: HistoryStore = HistoryStore(),
                cacheDirectory: URL? = nil) {
        self.wallets = wallets
        self.holdings = holdings
        self.prices = prices
        self.secret = secret
        self.priceService = priceService
        self.searchService = searchService
        self.locator = locator ?? TokenLocator(search: searchService)
        self.history = history
        self.quoteCache = JSONFileCache<QuoteSnapshot>(name: "quotes.json",
                                                       directory: cacheDirectory ?? history.directory)
        self.priceHistoryCache = PriceHistoryCache(directory: cacheDirectory ?? history.directory)
        self.hiddenIDs = Set(secret.hiddenTokenIDs())
        if let snap = quoteCache.load() {
            self.quotes = snap.prices
            self.quoteChanges = snap.changes
            self.quotedAt = snap.at
        }
    }

    public func hideToken(_ token: Token) {
        secret.hideToken(token.id)
        hiddenIDs.insert(token.id)
    }

    public func unhideToken(_ id: String) {
        secret.unhideToken(id)
        hiddenIDs.remove(id)
    }

    public var hiddenTokenRows: [(id: String, symbol: String)] {
        var seen = Set<String>()
        var out: [(id: String, symbol: String)] = []
        for h in holdings where hiddenIDs.contains(h.token.id) && !seen.contains(h.token.id) {
            seen.insert(h.token.id)
            out.append((id: h.token.id, symbol: h.token.symbol))
        }
        return out
    }

    private func applyHidden(_ rows: [PricedHolding]) -> [PricedHolding] {
        hiddenIDs.isEmpty ? rows : rows.filter { !hiddenIDs.contains($0.token.id) }
    }

    @ObservationIgnored private var quotes: [String: Decimal] = [:]
    @ObservationIgnored private var quoteChanges: [String: Double] = [:]
    @ObservationIgnored private var quotedAt: Date?
    @ObservationIgnored private let quoteCache: JSONFileCache<QuoteSnapshot>

    public static let quoteLifetime: TimeInterval = 240

    struct QuoteSnapshot: Codable {
        let at: Date
        let prices: [String: Decimal]
        let changes: [String: Double]
    }

    public static func live() -> PortfolioStore {
        let secret = SecretStore()
        let cg = CoinGeckoAuth(key: { secret.apiKey("coingecko") })
        let price = CompositePriceService(primary: DefiLlamaPriceService(),
                                          fallback: CoinGeckoPriceService(auth: cg))
        return PortfolioStore(wallets: [], holdings: [], prices: [:],
                              secret: secret,
                              priceService: price,
                              searchService: CoinGeckoSearchService(auth: cg))
    }

    public var hasRealWallets: Bool { !secret.loadWallets().isEmpty }

    public static func mock() -> PortfolioStore {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bookkeeper-mock-\(UUID().uuidString)", isDirectory: true)
        let history = HistoryStore(directory: dir)
        MockData.seedArchive(into: history)
        return PortfolioStore(wallets: MockData.wallets,
                              holdings: MockData.holdings,
                              prices: MockData.prices,
                              history: history)
    }

    private var dashboardPriced: [PricedHolding] {
        let perRow = applyHidden(Aggregation.price(holdings, with: prices))
        let combined = Aggregation.collapseBySymbolPerNetwork(perRow)
        return combined
    }

    public var dashboardRows: [PricedHolding] {
        Aggregation.withPercentages(dashboardPriced)
    }

    public var totalUSD: Decimal {
        Aggregation.total(dashboardPriced)
    }

    public var allTokens: [Token] {
        var seen = Set<String>()
        var out: [Token] = []
        for h in holdings where !seen.contains(h.token.id) {
            seen.insert(h.token.id); out.append(h.token)
        }
        return out
    }

    public var visibleTokens: [Token] {
        var seen = Set<String>()
        var out: [Token] = []
        let rows = applyHidden(Aggregation.price(holdings, with: prices))
        for r in rows where !seen.contains(r.token.id) {
            seen.insert(r.token.id); out.append(r.token)
        }
        return out
    }

    public var buckets: [(TokenKind, Decimal)] {
        Aggregation.bucketShares(dashboardPriced)
    }

    public var visiblePricedRows: [PricedHolding] {
        applyHidden(Aggregation.price(holdings, with: prices))
    }

    public func priceHistory(for token: Token, days: Int) async -> [PricePoint] {
        let key = Self.priceKey(for: token)
        if let cached = await priceHistoryCache.points(for: key, days: days) { return cached }
        guard let fetched = try? await historicalPriceService.history(for: token, days: days)
        else { return [] }
        await priceHistoryCache.store(fetched, for: key, days: days)
        return fetched
    }

    public var walletShares: [(nickname: String, usd: Decimal)] {
        wallets.compactMap { w in
            let v = rows(forWallet: w.id).reduce(Decimal(0)) { $0 + ($1.usdValue ?? 0) }
            return v > 0 ? (w.nickname, v) : nil
        }
        .sorted { $0.usd > $1.usd }
    }

    public var chainShares: [(chain: Chain?, pct: Decimal, usd: Decimal)] {
        let perRow = applyHidden(Aggregation.price(holdings, with: prices))
        var order: [Chain?] = []
        var sums: [Chain?: Decimal] = [:]
        for r in perRow {
            guard let v = r.usdValue else { continue }
            let c = r.token.chain
            if sums[c] == nil { order.append(c) }
            sums[c, default: 0] += v
        }
        let total = sums.values.reduce(0, +)
        guard total > 0 else { return [] }
        return order.map { (chain: $0, pct: sums[$0]! / total * 100, usd: sums[$0]!) }
    }

    public func rows(forWallet walletId: String) -> [PricedHolding] {
        let scoped = holdings.filter { $0.walletId == walletId }
        let priced = applyHidden(Aggregation.price(scoped, with: prices))
        return Aggregation.withPercentages(priced)
    }

    public func groupedRows(forWallet walletId: String) -> [(network: Network, rows: [PricedHolding])] {
        Self.grouped(rows(forWallet: walletId))
    }

    public static func grouped(_ rows: [PricedHolding]) -> [(network: Network, rows: [PricedHolding])] {
        var order: [Network] = []
        var groups: [Network: [PricedHolding]] = [:]
        for row in rows {
            let net = Network.of(row.token)
            if groups[net] == nil {
                order.append(net)
                groups[net] = []
            }
            groups[net]!.append(row)
        }
        func total(_ rows: [PricedHolding]) -> Decimal {
            rows.reduce(0) { $0 + ($1.usdValue ?? 0) }
        }
        return order
            .enumerated()
            .sorted { a, b in
                let ta = total(groups[a.element]!), tb = total(groups[b.element]!)
                return ta == tb ? a.offset < b.offset : ta > tb
            }
            .map { (network: $0.element,
                    rows: groups[$0.element]!.sorted { ($0.usdValue ?? -1) > ($1.usdValue ?? -1) }) }
    }

    @MainActor
    public func refresh(force: Bool = false) async {
        isLoading = true
        lastError = nil
        defer { isLoading = false }

        adoptDemoIfEdited()
        let secrets = secret.loadWallets()
        let manuals = secret.manualHoldings()
        guard !secrets.isEmpty || !manuals.isEmpty else {
            wallets = MockData.wallets
            holdings = MockData.holdings
            prices = MockData.prices
            return
        }

        var newWallets: [Wallet] = []
        var newHoldings: [Holding] = []
        for s in secrets {
            newWallets.append(Wallet(id: s.nickname, nickname: s.nickname,
                                     manualNetwork: s.network.isEmpty ? nil : s.network))
            newHoldings += Self.manualHoldings(for: s, manuals: manuals)
        }

        let keys = Array(Set(newHoldings.map { Self.priceKey(for: $0.token) }))
        let stale = quotedAt.map { Date().timeIntervalSince($0) >= Self.quoteLifetime } ?? true
        if !keys.isEmpty, force || stale {
            do {
                let fresh = try await priceService.prices(forKeys: keys)
                for (k, v) in fresh { quotes[k] = v }
                quotedAt = Date()
            } catch {
                lastError = (lastError.map { $0 + " · " } ?? "") + "price fetch failed"
            }
            if let ch = try? await priceService.changes24h(forKeys: keys) {
                for (k, v) in ch { quoteChanges[k] = v }
            }
            quoteCache.save(QuoteSnapshot(at: quotedAt ?? Date(),
                                          prices: quotes, changes: quoteChanges))
        }

        change24h = Self.changeMap(for: newHoldings, changes: quoteChanges)

        wallets = newWallets
        holdings = newHoldings
        prices = Self.priceStates(for: newHoldings, quotes: quotes)
        lastUpdated = Date()
    }

    public func historyPoints() -> [HistoryStore.Point] { history.load() }

    public var historyStamp: Date? { history.stamp }

    public var archivedToday: Bool { history.hasMark() }

    @MainActor
    @discardableResult
    public func archiveToday() -> Bool {
        let total = totalUSD
        guard total > 0 else {
            lastError = "Nothing to archive yet — refresh so there are values to record."
            return false
        }
        var breakdown: [String: Decimal] = [:]
        for share in walletShares { breakdown[share.nickname] = share.usd }
        return history.archive(total: total, breakdown: breakdown)
    }

    @MainActor
    @discardableResult
    public func archiveIfDue(_ cadence: HistoryStore.Cadence, now: Date = Date()) -> Bool {
        guard hasRealWallets,
              HistoryStore.isDue(cadence, marks: history.load().map(\.date), now: now) else { return false }
        return archiveToday()
    }

    @MainActor

    public func breakdown(forSymbol symbol: String) -> [(wallet: String, network: Network, amount: Decimal, usd: Decimal?)] {
        holdings.filter { $0.token.symbol == symbol }.map { h in
            var usd: Decimal?
            if case .priced(let p) = (prices[h.token.id] ?? .unpriced) { usd = h.amount * p }
            return (wallet: h.walletId, network: Network.of(h.token), amount: h.amount, usd: usd)
        }
    }

    @MainActor
    public func addWallet(nickname: String) async {
        secret.addWallet(WalletSecret(nickname: nickname))
        await refresh()
    }

    public func manualHoldings(forWallet walletId: String) -> [ManualHolding] {
        secret.manualHoldings().filter { $0.walletId == walletId }
    }

    @MainActor
    public func addToken(walletId: String, query: String, amount: Decimal,
                         network: String? = nil) async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, !walletId.isEmpty else { return }
        guard let found = await locator.find(text) else {
            lastError = TokenLocator.looksLikeContract(text)
                ? "Couldn't find that contract on any network we price."
                : "No coin found for that name. Try the contract address instead."
            return
        }
        let chosen = found.isOnChain ? found.networkName
            : (network.flatMap { found.availableNetworks.contains($0) ? $0 : nil } ?? found.networkName)
        let existing = secret.manualHoldings().first {
            $0.walletId == walletId
            && $0.symbol.caseInsensitiveCompare(found.symbol) == .orderedSame
            && $0.networkName == chosen
        }
        secret.addManualHolding(ManualHolding(walletId: walletId, symbol: found.symbol,
                                              amount: (existing?.amount ?? 0) + amount,
                                              network: found.network,
                                              contractAddress: found.contract,
                                              coingeckoId: found.coingeckoId,
                                              networkName: chosen))
        if let net = found.network, let ca = found.contract {
            quotes["\(net):\(ca)"] = found.price
        } else if let id = found.coingeckoId {
            quotes["coingecko:\(id)"] = found.price
        }
        rebuildLocally()
    }

    public func preview(_ query: String) async -> TokenLocator.Found? {
        await locator.find(query)
    }

    public func lookup(_ query: String) async -> TokenLocator.Outcome {
        await locator.lookup(query)
    }

    public func manualHolding(walletId: String, symbol: String,
                              network: String? = nil) -> ManualHolding? {
        secret.manualHoldings().first {
            $0.walletId == walletId
            && $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame
            && (network == nil || $0.networkName == network)
        }
    }

    public func isEditable(walletId: String, symbol: String, network: String? = nil) -> Bool {
        manualHolding(walletId: walletId, symbol: symbol, network: network) != nil
    }

    @MainActor
    public func setManualNetwork(walletId: String, symbol: String,
                                 from: String, to: String) async {
        guard from != to,
              let existing = manualHolding(walletId: walletId, symbol: symbol, network: from)
        else { return }

        var network: String?
        var contract: String?
        var coingeckoId = existing.coingeckoId
        var priced = false

        if let ca = existing.contractAddress, let key = TokenLocator.networkKey(forDisplayName: to),
           let hit = await locator.priced(contract: ca, onNetwork: key) {
            network = hit.network
            contract = hit.contract
            quotes["\(key):\(ca.lowercased())"] = hit.price
            priced = true
        } else if let id = coingeckoId {
            priced = quotes["coingecko:\(id)"] != nil
            if !priced, let hit = await locator.find(existing.symbol), hit.coingeckoId == id {
                quotes["coingecko:\(id)"] = hit.price
                priced = true
            }
        } else if let hit = await locator.find(existing.symbol), let id = hit.coingeckoId {
            coingeckoId = id
            quotes["coingecko:\(id)"] = hit.price
            priced = true
        }

        secret.removeManualHolding(walletId: walletId, symbol: symbol, network: from)
        secret.addManualHolding(ManualHolding(walletId: walletId, symbol: existing.symbol,
                                              amount: existing.amount,
                                              network: network,
                                              contractAddress: contract,
                                              coingeckoId: coingeckoId,
                                              networkName: to))
        if !priced {
            lastError = "Moved \(existing.symbol) to \(to), but nothing prices it there — "
                      + "the amount is kept, the value will show as \u{2014}."
        }
        rebuildLocally()
    }

    @MainActor
    public func setManualAmount(walletId: String, symbol: String, amount: Decimal,
                                network: String? = nil) async {
        guard amount > 0,
              let existing = manualHolding(walletId: walletId, symbol: symbol, network: network)
        else { return }
        secret.addManualHolding(ManualHolding(walletId: walletId, symbol: existing.symbol,
                                              amount: amount,
                                              network: existing.network,
                                              contractAddress: existing.contractAddress,
                                              coingeckoId: existing.coingeckoId,
                                              networkName: existing.networkName))
        rebuildLocally()
    }

    @MainActor
    public func removeManualToken(walletId: String, symbol: String,
                                  network: String? = nil) async {
        secret.removeManualHolding(walletId: walletId, symbol: symbol, network: network)
        rebuildLocally()
    }

    @MainActor
    public func setWalletNetwork(nickname: String, network: String) async {
        secret.setWalletNetwork(nickname: nickname,
                                network: network.trimmingCharacters(in: .whitespaces))
        await refresh()
    }

    @MainActor
    public func renameWallet(from old: String, to new: String) async {
        let clean = new.trimmingCharacters(in: .whitespaces)
        secret.renameWallet(from: old, to: new)
        if clean != old, secret.loadWallets().contains(where: { $0.nickname == clean }) {
            history.renameWallet(from: old, to: clean)
        }
        await refresh()
    }

    public func walletColorHex(_ nickname: String) -> String? { secret.walletColor(nickname) }

    public struct WalletColor: Sendable, Equatable {
        public let hex: String
        public let romaji: String
        public let kanji: String
        public var name: String { "\(romaji) \(kanji)" }

        public init(_ hex: String, _ romaji: String, _ kanji: String) {
            self.hex = hex
            self.romaji = romaji
            self.kanji = kanji
        }
    }

    public static let walletColors: [WalletColor] = [
        WalletColor("#90B44B", "Hiwamoegi", "鶸萌黄"),
        WalletColor("#E83015", "Syojyohi", "猩猩緋"),
        WalletColor("#D19826", "Yamabukicha", "山吹茶"),
        WalletColor("#7B90D2", "Benimidori", "紅碧"),
        WalletColor("#5DAC81", "Wakatake", "若竹"),
        WalletColor("#986DB2", "Hashita", "半"),
        WalletColor("#2EA9DF", "Tsuyukusa", "露草"),
        WalletColor("#C1693C", "Kaba", "樺"),
        WalletColor("#E03C8A", "Tsutsuji", "躑躅"),
        WalletColor("#3A8FB7", "Chigusa", "千草"),
        WalletColor("#E98B2A", "Beniukon", "紅鬱金"),
        WalletColor("#D0104C", "Karakurenai", "韓紅花"),
        WalletColor("#DC9FB4", "Nadeshiko", "撫子"),
        WalletColor("#F596AA", "Momo", "桃"),
        WalletColor("#B481BB", "Benifuji", "紅藤"),
        WalletColor("#A5DEE4", "Kamenozoki", "瓶覗"),
        WalletColor("#81C7D4", "Mizu", "水"),
        WalletColor("#7DB9DE", "Wasurenagusa", "勿忘草"),
        WalletColor("#A8D8B9", "Byakuroku", "白緑"),
        WalletColor("#86C166", "Nae", "苗"),
        WalletColor("#F7D94C", "Nanohana", "菜の花"),
        WalletColor("#FFB11B", "Yamabuki", "山吹"),
        WalletColor("#FB966E", "Araisyu", "洗朱"),
        WalletColor("#E87A90", "Usubeni", "薄紅")
    ]

    public static let walletPalette: [String] = walletColors.map(\.hex)

    public static func walletColorName(_ hex: String) -> String? {
        walletColors.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }?.name
    }

    public func walletTintHex(_ nickname: String) -> String {
        if let chosen = secret.walletColor(nickname) { return chosen }
        if let i = orderedWalletNames.firstIndex(of: nickname) {
            return Self.walletPalette[i % Self.walletPalette.count]
        }
        let h = nickname.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return Self.walletPalette[h % Self.walletPalette.count]
    }

    public func walletTints(for names: [String]) -> [String: String] {
        var out: [String: String] = [:]
        var used = Set<String>()
        for name in names where orderedWalletNames.contains(name) || secret.walletColor(name) != nil {
            let hex = walletTintHex(name)
            out[name] = hex
            used.insert(hex.uppercased())
        }
        var pool = Self.walletPalette.filter { !used.contains($0.uppercased()) }
        for name in names.filter({ out[$0] == nil }).sorted() {
            if pool.isEmpty { pool = Self.walletPalette }
            out[name] = pool.removeFirst()
        }
        return out
    }

    public func walletPosition(_ nickname: String) -> (x: Double, y: Double)? {
        secret.walletPosition(nickname)
    }

    @MainActor
    public func setWalletPosition(_ nickname: String, x: Double, y: Double) {
        secret.setWalletPosition(nickname, x: x, y: y)
    }

    @MainActor
    public func setWalletColor(_ nickname: String, hex: String) {
        secret.setWalletColor(nickname, hex)
        wallets = wallets
    }

    public var orderedWalletNames: [String] {
        let stored = secret.walletOrder()
        let present = wallets.map(\.nickname)
        let placed = stored.filter { present.contains($0) }
        return placed + present.filter { !placed.contains($0) }
    }

    public var orderedWallets: [Wallet] {
        let byName = Dictionary(wallets.map { ($0.nickname, $0) }, uniquingKeysWith: { a, _ in a })
        return orderedWalletNames.compactMap { byName[$0] }
    }

    @MainActor
    public func setWalletOrder(_ names: [String]) {
        secret.setWalletOrder(names)
        wallets = wallets
    }

    @MainActor
    public func removeWallet(nickname: String) async {
        for m in secret.manualHoldings() where m.walletId == nickname {
            secret.removeManualHolding(walletId: nickname, symbol: m.symbol)
        }
        secret.removeWallet(nickname: nickname)
        await refresh()
    }

    public func apiKey(_ name: String) -> String? { secret.apiKey(name) }
    public func setAPIKey(_ name: String, _ value: String?) { secret.setAPIKey(name, value) }

    static func manualHoldings(for s: WalletSecret, manuals: [ManualHolding]) -> [Holding] {
        var out: [Holding] = []
        for m in manuals where m.walletId == s.nickname {
            let token: Token
            if let net = m.network, let ca = m.contractAddress {
                let chain = Chain.allCases.first { DefiLlamaPriceService.llamaChainKey($0) == net }
                token = Token(symbol: m.symbol, name: m.symbol, decimals: 18, chain: chain,
                              contractAddress: ca, coingeckoId: nil,
                              kind: kind(for: m.symbol), colorHex: color(for: m.symbol),
                              manualNetwork: chain == nil ? m.networkName : nil,
                              llamaNetwork: chain == nil ? net : nil)
            } else {
                let named = m.networkName.isEmpty
                    ? (s.network.isEmpty ? nil : s.network) : m.networkName
                let onKnownChain = Chain.allCases.first { $0.displayName == named }
                token = Token(symbol: m.symbol, name: m.symbol, decimals: 0,
                              chain: onKnownChain,
                              contractAddress: nil, coingeckoId: m.coingeckoId,
                              kind: kind(for: m.symbol), colorHex: color(for: m.symbol),
                              manualNetwork: named)
            }
            out.append(Holding(walletId: s.nickname, token: token, amount: m.amount))
        }
        return out
    }

    @MainActor
    public func rebuildLocally() {
        let adopted = adoptDemoIfEdited()
        let secrets = secret.loadWallets()
        let manuals = secret.manualHoldings()
        if adopted {
            wallets = secrets.map { Wallet(id: $0.nickname, nickname: $0.nickname,
                                           manualNetwork: $0.network.isEmpty ? nil : $0.network) }
        }
        var out: [Holding] = []
        for s in secrets {
            out += Self.manualHoldings(for: s, manuals: manuals)
        }
        holdings = out
        prices = Self.priceStates(for: out, quotes: quotes)
        change24h = Self.changeMap(for: out, changes: quoteChanges)
    }

    @discardableResult
    func adoptDemoIfEdited() -> Bool {
        let manuals = secret.manualHoldings()
        let demoIds = Set(MockData.wallets.map(\.id))
        guard secret.loadWallets().isEmpty, !manuals.isEmpty,
              manuals.allSatisfy({ demoIds.contains($0.walletId) }) else { return false }
        let name = Dictionary(uniqueKeysWithValues: MockData.wallets.map { ($0.id, $0.nickname) })
        for w in MockData.wallets { secret.addWallet(WalletSecret(nickname: w.nickname)) }
        for h in MockData.holdings {
            guard let owner = name[h.walletId] else { continue }
            let t = h.token
            let held: ManualHolding
            if t.symbol == "ETH", let chain = t.chain {
                held = ManualHolding(walletId: owner, symbol: t.symbol, amount: h.amount,
                                     coingeckoId: "ethereum", networkName: chain.displayName)
            } else if let ca = t.contractAddress, let chain = t.chain {
                held = ManualHolding(walletId: owner, symbol: t.symbol, amount: h.amount,
                                     network: DefiLlamaPriceService.llamaChainKey(chain),
                                     contractAddress: ca, networkName: chain.displayName)
            } else if let ca = t.contractAddress, let net = t.llamaNetwork {
                held = ManualHolding(walletId: owner, symbol: t.symbol, amount: h.amount,
                                     network: net, contractAddress: ca, networkName: t.manualNetwork ?? "")
            } else {
                held = ManualHolding(walletId: owner, symbol: t.symbol, amount: h.amount,
                                     coingeckoId: t.coingeckoId, networkName: t.manualNetwork ?? "")
            }
            secret.addManualHolding(held)
        }
        for m in manuals {
            guard let owner = name[m.walletId] else { continue }
            secret.removeManualHolding(walletId: m.walletId, symbol: m.symbol, network: m.networkName)
            secret.addManualHolding(ManualHolding(walletId: owner, symbol: m.symbol, amount: m.amount,
                                                  network: m.network, contractAddress: m.contractAddress,
                                                  coingeckoId: m.coingeckoId, networkName: m.networkName))
        }
        return true
    }

    static func priceStates(for holdings: [Holding],
                            quotes: [String: Decimal]) -> [String: PriceState] {
        var out: [String: PriceState] = [:]
        for h in holdings {
            if let p = quotes[priceKey(for: h.token)] { out[h.token.id] = .priced(usd: p) }
            else { out[h.token.id] = .unpriced }
        }
        return out
    }

    static func changeMap(for holdings: [Holding],
                          changes: [String: Double]) -> [String: Double] {
        var out: [String: Double] = [:]
        for h in holdings where out[h.token.id] == nil {
            if let c = changes[priceKey(for: h.token)] { out[h.token.id] = c }
        }
        return out
    }

    static func priceKey(for token: Token) -> String {
        if let ca = token.contractAddress, ca != "native", let chain = token.chain {
            return DefiLlamaPriceService.llamaKey(chain: chain, contract: ca)
        }
        if let ca = token.contractAddress, let net = token.llamaNetwork { return "\(net):\(ca)" }
        if let cg = token.coingeckoId { return "coingecko:\(cg)" }
        return "coingecko:ethereum"
    }

    static func kind(for symbol: String) -> TokenKind {
        TokenClassifier.kind(for: symbol)
    }

    private static let palette = ["#6B7BE8","#F4A07A","#3B82C4","#7FBF6B","#FF6600","#8A6FE8",
                                  "#E8C66B","#6BE8C0","#E86B9F","#9FE86B","#6BA8E8","#E8746B"]

    static func color(for symbol: String) -> String {
        let h = symbol.uppercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fffffff }
        return palette[h % palette.count]
    }
}
