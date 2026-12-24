import XCTest
@testable import BookkeeperCore

private final class RecordingFetcher: DataFetcher, @unchecked Sendable {
    let body: String
    private(set) var urls: [URL] = []
    init(body: String) { self.body = body }
    func data(from url: URL, headers: [String: String]) async throws -> Data {
        urls.append(url)
        return Data(body.utf8)
    }
}

private struct StubSearchService: CoinSearchService {
    let ids: [String: String]
    func coinId(forSymbol symbol: String) async -> String? { ids[symbol.lowercased()] }
}

private struct DeadFetcher: DataFetcher {
    func data(from url: URL, headers: [String: String]) async throws -> Data { throw URLError(.cannotConnectToHost) }
}

private struct NoDeploymentsSearch: CoinSearchService {
    func coinId(forSymbol symbol: String) async -> String? { "usd-coin" }
    func deployments(forCoin id: String) async -> CoinDeployments? { nil }
    var answersDeployments: Bool { true }
}

private struct DeadSearch: CoinSearchService {
    func coinId(forSymbol symbol: String) async -> String? { nil }
    func search(forSymbol symbol: String) async -> SearchHit { .unreachable }
}

final class TokenLocatorTests: XCTestCase {

    private let degen = "0x4ed4e862860bed51a9570b96d89af5e1b0efefed"

    func test_recognisesAContractAddress() {
        XCTAssertTrue(TokenLocator.looksLikeContract(degen))
        XCTAssertTrue(TokenLocator.looksLikeContract("  " + degen.uppercased() + "  "))
    }

    func test_treatsAnythingElseAsAName() {
        for text in ["Monero", "XMR", "siacoin", "0x123", ""] {
            XCTAssertFalse(TokenLocator.looksLikeContract(text), "\(text) is not an address")
        }
    }

    func test_aSearchThatCannotBeAskedIsUnreachableNotNotFound() async {
        let outcome = await TokenLocator(fetcher: DeadFetcher(), search: DeadSearch()).lookup("AAVE")
        XCTAssertEqual(outcome, .unreachable)
    }

    func test_aPriceThatCannotBeFetchedIsUnreachable() async {
        let outcome = await TokenLocator(fetcher: DeadFetcher(), search: StubSearchService(ids: ["aave": "aave"]))
            .lookup("AAVE")
        XCTAssertEqual(outcome, .unreachable)
        let contract = await TokenLocator(fetcher: DeadFetcher(), search: StubSearchService(ids: [:])).lookup(degen)
        XCTAssertEqual(contract, .unreachable)
    }

    func test_anAnswerWithNoMatchIsNotFound() async {
        let outcome = await TokenLocator(fetcher: RecordingFetcher(body: #"{"coins":{}}"#),
                                         search: StubSearchService(ids: [:])).lookup("NOSUCHCOIN")
        XCTAssertEqual(outcome, .notFound)
        let searchSays = await CoinGeckoSearchService(fetcher: RecordingFetcher(body: #"{"coins":[]}"#))
            .search(forSymbol: "NOSUCHCOIN")
        XCTAssertEqual(searchSays, .none)
    }

    func test_aCoinWhoseNetworksCouldNotBeAskedIsNotFiledUnderItsOwnName() async {
        let price = #"{"coins":{"coingecko:usd-coin":{"price":1.0,"symbol":"USDC","confidence":0.99}}}"#
        let outcome = await TokenLocator(fetcher: RecordingFetcher(body: price), search: NoDeploymentsSearch()).lookup("USDC")
        XCTAssertEqual(outcome, .unreachable, "never a network called 'Usd Coin'")
    }

    func test_discoversTheNetworkAContractLivesOn() async {
        let json = """
        {"coins":{"base:\(degen)":
        {"decimals":18,"symbol":"DEGEN","price":0.00103,"timestamp":1789262540,"confidence":0.99}}}
        """
        let fetcher = RecordingFetcher(body: json)
        let found = await TokenLocator(fetcher: fetcher, search: StubSearchService(ids: [:])).find(degen)

        XCTAssertEqual(found?.symbol, "DEGEN")
        XCTAssertEqual(found?.network, "base")
        XCTAssertEqual(found?.networkName, "Base")
        XCTAssertEqual(found?.contract, degen)
        XCTAssertEqual(found?.decimals, 18)
        XCTAssertTrue(found?.isOnChain == true)
        XCTAssertEqual(fetcher.urls.count, 1, "every chain is probed in a single request")
    }

    func test_probesEveryChainInOneRequest() async {
        let fetcher = RecordingFetcher(body: #"{"coins":{}}"#)
        _ = await TokenLocator(fetcher: fetcher, search: StubSearchService(ids: [:])).find(degen)
        let url = fetcher.urls.first?.absoluteString ?? ""
        for chain in TokenLocator.chains {
            XCTAssertTrue(url.contains("\(chain.key):\(degen)"), "\(chain.key) was searched")
        }
    }

    func test_picksTheMostConfidentChainWhenAddressExistsOnSeveral() async {
        let json = """
        {"coins":{
          "ethereum:\(degen)":{"decimals":18,"symbol":"X","price":1.0,"confidence":0.4},
          "polygon:\(degen)":{"decimals":18,"symbol":"X","price":1.0,"confidence":0.99}
        }}
        """
        let found = await TokenLocator(fetcher: RecordingFetcher(body: json),
                                       search: StubSearchService(ids: [:])).find(degen)
        XCTAssertEqual(found?.network, "polygon")
        XCTAssertEqual(found?.networkName, "Polygon")
    }

    func test_returnsNothingWhenNoChainHasIt() async {
        let found = await TokenLocator(fetcher: RecordingFetcher(body: #"{"coins":{}}"#),
                                       search: StubSearchService(ids: [:])).find(degen)
        XCTAssertNil(found)
    }

    func test_searchesChainsTheAppDoesNotScan() {
        let keys = TokenLocator.chains.map(\.key)
        for unscanned in ["polygon", "optimism", "bsc", "avax"] {
            XCTAssertTrue(keys.contains(unscanned), "\(unscanned) is searchable")
        }
    }

    func test_findsMoneroByName() async {
        let json = """
        {"coins":{"coingecko:monero":{"symbol":"XMR","price":541.12,"confidence":0.99}}}
        """
        let found = await TokenLocator(fetcher: RecordingFetcher(body: json),
                                       search: StubSearchService(ids: ["monero": "monero"])).find("Monero")

        XCTAssertEqual(found?.symbol, "XMR")
        XCTAssertEqual(found?.coingeckoId, "monero")
        XCTAssertEqual(found?.networkName, "Monero")
        XCTAssertNil(found?.network, "not an EVM chain")
        XCTAssertNil(found?.contract, "no contract exists to store")
        XCTAssertFalse(found?.isOnChain == true)
    }

    func test_namesAMultiWordCoinsNetworkProperly() {
        XCTAssertEqual(TokenLocator.prettyNetwork(fromCoinId: "siacoin"), "Siacoin")
        XCTAssertEqual(TokenLocator.prettyNetwork(fromCoinId: "bitcoin-cash"), "Bitcoin Cash")
    }

    func test_returnsNothingForANameThatResolvesToNoCoin() async {
        let found = await TokenLocator(fetcher: RecordingFetcher(body: #"{"coins":{}}"#),
                                       search: StubSearchService(ids: [:])).find("not a coin")
        XCTAssertNil(found)
    }

    func test_ignoresEmptyInput() async {
        let found = await TokenLocator(fetcher: RecordingFetcher(body: #"{"coins":{}}"#),
                                       search: StubSearchService(ids: [:])).find("   ")
        XCTAssertNil(found)
    }
}

final class NetworkChoiceTests: XCTestCase {

    private final class StubFetcher2: DataFetcher, @unchecked Sendable {
        let body: String
        init(_ b: String) { body = b }
        func data(from url: URL, headers: [String: String]) async throws -> Data { Data(body.utf8) }
    }
    private struct Search: CoinSearchService {
        let ids: [String: String]
        func coinId(forSymbol symbol: String) async -> String? { ids[symbol.lowercased()] }
    }

    func test_ethOffersItsThreeNetworks() async {
        let json = #"{"coins":{"coingecko:ethereum":{"symbol":"ETH","price":2523.04,"confidence":0.99}}}"#
        let found = await TokenLocator(fetcher: StubFetcher2(json),
                                       search: Search(ids: ["eth": "ethereum"])).find("ETH")

        XCTAssertTrue(found?.needsNetworkChoice == true)
        XCTAssertEqual(found?.availableNetworks, ["Ethereum", "Arbitrum", "Base"])
        XCTAssertEqual(found?.networkName, "Ethereum", "defaults to the first, the form can change it")
    }

    func test_moneroOffersNoChoice() async {
        let json = #"{"coins":{"coingecko:monero":{"symbol":"XMR","price":541.12,"confidence":0.99}}}"#
        let found = await TokenLocator(fetcher: StubFetcher2(json),
                                       search: Search(ids: ["monero": "monero"])).find("Monero")

        XCTAssertFalse(found?.needsNetworkChoice == true)
        XCTAssertTrue(found?.availableNetworks.isEmpty == true)
        XCTAssertEqual(found?.networkName, "Monero")
    }

    func test_aContractIsNeverAsked() async {
        let addr = "0x1f9840a85d5af5bf1d1762f925bdaddc4201f984"
        let json = "{\"coins\":{\"ethereum:\(addr)\":{\"decimals\":18,\"symbol\":\"UNI\",\"price\":6.38,\"confidence\":0.99}}}"
        let found = await TokenLocator(fetcher: StubFetcher2(json), search: Search(ids: [:])).find(addr)

        XCTAssertFalse(found?.needsNetworkChoice == true)
        XCTAssertEqual(found?.networkName, "Ethereum")
    }

    func test_sameCoinOnTwoNetworksAreDistinctHoldings() {
        func eth(on network: String) -> Token {
            Token(symbol: "ETH", name: "ETH", decimals: 0, chain: nil, contractAddress: nil,
                  coingeckoId: "ethereum", kind: .ethFamily, colorHex: "#6B7BE8",
                  manualNetwork: network)
        }
        XCTAssertNotEqual(eth(on: "Base").id, eth(on: "Arbitrum").id,
                          "otherwise the two collapse into one row and double-count")
    }
}

final class ContractIdentityTests: XCTestCase {

    private struct RegisterStub: CoinSearchService {
        let bySymbol: [String: String]
        let byContract: [String: CoinIdentity]
        func coinId(forSymbol symbol: String) async -> String? { bySymbol[symbol.lowercased()] }
        func identity(platform: String, contract: String) async -> CoinIdentity? {
            byContract["\(platform):\(contract.lowercased())"]
        }
    }

    private let matic = "0x7d1afa7b718fb893db30a3abc0cfc608aacfebb0"

    private var priceBody: String {
        #"{"coins":{"ethereum:0x7d1afa7b718fb893db30a3abc0cfc608aacfebb0":"#
        + #"{"decimals":18,"symbol":"WMATIC","price":0.097,"confidence":0.99}}}"#
    }

    func test_theRegistersNameWinsOverTheContractsFrozenTicker() async {
        let search = RegisterStub(
            bySymbol: [:],
            byContract: ["ethereum:\(matic)": CoinIdentity(id: "polygon-ecosystem-token",
                                                           symbol: "POL")])
        let locator = TokenLocator(fetcher: RecordingFetcher(body: priceBody), search: search)
        let found = await locator.find(matic)
        XCTAssertEqual(found?.symbol, "POL", "not the contract's frozen WMATIC")
        XCTAssertEqual(found?.coingeckoId, "polygon-ecosystem-token",
                       "and the id comes back, so the logo can match a search by ticker")
        XCTAssertEqual(found?.networkName, "Ethereum")
        XCTAssertEqual(found?.contract, matic, "the address is still what prices it")
    }

    func test_withoutTheRegisterTheContractsTickerStillStands() async {
        let locator = TokenLocator(fetcher: RecordingFetcher(body: priceBody),
                                   search: RegisterStub(bySymbol: [:], byContract: [:]))
        let found = await locator.find(matic)
        XCTAssertEqual(found?.symbol, "WMATIC")
        XCTAssertNil(found?.coingeckoId)
    }

    func test_everyChainWeSearchCanBeAskedAboutByContract() {
        for chain in TokenLocator.chains {
            XCTAssertNotNil(CoinGeckoSearchService.platformIds[chain.key],
                            "\(chain.key) has no CoinGecko platform id, so a contract "
                            + "found there could never be identified")
        }
    }

    func test_networkKeyTranslatesADisplayNameBack() {
        XCTAssertEqual(TokenLocator.networkKey(forDisplayName: "Arbitrum"), "arbitrum")
        XCTAssertEqual(TokenLocator.networkKey(forDisplayName: "BNB Chain"), "bsc")
        XCTAssertEqual(TokenLocator.networkKey(forDisplayName: "base"), "base", "case-insensitive")
        XCTAssertNil(TokenLocator.networkKey(forDisplayName: "Monero"), "not an EVM chain we price")
    }
}

final class CoinNetworkTests: XCTestCase {

    private struct Register: CoinSearchService {
        var ids: [String: String] = [:]
        var deployed: [String: CoinDeployments] = [:]
        func coinId(forSymbol symbol: String) async -> String? { ids[symbol.lowercased()] }
        func deployments(forCoin id: String) async -> CoinDeployments? { deployed[id] }
    }

    private func locator(_ register: Register, price body: String) -> TokenLocator {
        TokenLocator(fetcher: RecordingFetcher(body: body), search: register)
    }

    private let aaveBody = #"{"coins":{"coingecko:aave":{"symbol":"AAVE","price":152.3,"confidence":0.99}}}"#
    private let xmrBody = #"{"coins":{"coingecko:monero":{"symbol":"XMR","price":1078.43,"confidence":0.99}}}"#

    func test_aTokenIsReportedOnItsHomeChainNotOnAChainNamedAfterItself() async {
        let register = Register(
            ids: ["aave": "aave"],
            deployed: ["aave": CoinDeployments(homePlatform: "ethereum",
                                               contracts: ["ethereum": "0xaave"])])
        let found = await locator(register, price: aaveBody).find("AAVE")
        XCTAssertEqual(found?.networkName, "Ethereum", "not \"Aave\"")
        XCTAssertEqual(found?.coingeckoId, "aave")
    }

    func test_aSingleDeploymentIsNotAChoice() async {
        let register = Register(
            ids: ["aave": "aave"],
            deployed: ["aave": CoinDeployments(homePlatform: "ethereum",
                                               contracts: ["ethereum": "0xaave"])])
        let found = await locator(register, price: aaveBody).find("AAVE")
        XCTAssertEqual(found?.availableNetworks, [], "one deployment, no question")
        XCTAssertEqual(found?.needsNetworkChoice, false)
    }

    func test_aWidelyDeployedCoinOffersTheNetworksWeKnowFirst() async {
        let register = Register(
            ids: ["usdc": "usd-coin"],
            deployed: ["usd-coin": CoinDeployments(
                homePlatform: "ethereum",
                contracts: ["algorand": "0x1", "aptos": "0x2", "hedera-hashgraph": "0x3",
                            "ethereum": "0x4", "hyperevm": "0x5", "base": "0x6",
                            "arbitrum-one": "0x7", "stellar": "0x8"])])
        let body = #"{"coins":{"coingecko:usd-coin":{"symbol":"USDC","price":1.0,"confidence":0.99}}}"#
        let found = await locator(register, price: body).find("USDC")
        let names = found?.availableNetworks ?? []

        XCTAssertEqual(names.first, "Ethereum", "home chain still leads")
        let known = ["Ethereum", "HyperEVM", "Base", "Arbitrum"]
        XCTAssertEqual(Array(names.prefix(known.count)).sorted(), known.sorted(),
                       "every network the app can name comes before any it cannot")
        XCTAssertTrue(names.contains("Algorand"),
                      "a chain we cannot name is still offered — just not first")
    }

    func test_aMultiChainTokenOffersItsChainsWithHomeFirst() async {
        let register = Register(
            ids: ["pepe": "pepe"],
            deployed: ["pepe": CoinDeployments(
                homePlatform: "ethereum",
                contracts: ["arbitrum-one": "0xa", "avalanche": "0xb",
                            "binance-smart-chain": "0xc", "ethereum": "0xd"])])
        let found = await locator(register, price: #"{"coins":{"coingecko:pepe":{"symbol":"PEPE","price":0.00001,"confidence":0.99}}}"#).find("PEPE")
        XCTAssertEqual(found?.networkName, "Ethereum", "home chain is the default")
        XCTAssertEqual(found?.availableNetworks,
                       ["Ethereum", "Arbitrum", "Avalanche", "BNB Chain"],
                       "home first, then the rest — under OUR names, not CoinGecko's")
        XCTAssertTrue(found?.needsNetworkChoice == true)
    }

    func test_aCoinThatIsItsOwnChainKeepsItsOwnName() async {
        let register = Register(
            ids: ["xmr": "monero"],
            deployed: ["monero": CoinDeployments(homePlatform: nil, contracts: [:])])
        let found = await locator(register, price: xmrBody).find("XMR")
        XCTAssertEqual(found?.networkName, "Monero")
        XCTAssertEqual(found?.availableNetworks, [])
    }

    func test_withoutTheRegisterItFallsBackToTheCoinsOwnName() async {
        let register = Register(ids: ["xmr": "monero"], deployed: [:])
        let found = await locator(register, price: xmrBody).find("XMR")
        XCTAssertEqual(found?.networkName, "Monero")
    }

    func test_ethKeepsItsThreeNetworks() async {
        let register = Register(
            ids: ["eth": "ethereum"],
            deployed: ["ethereum": CoinDeployments(homePlatform: nil, contracts: [:])])
        let found = await locator(register, price: #"{"coins":{"coingecko:ethereum":{"symbol":"ETH","price":2523.04,"confidence":0.99}}}"#).find("ETH")
        XCTAssertEqual(found?.availableNetworks, ["Ethereum", "Arbitrum", "Base"])
        XCTAssertEqual(found?.networkName, "Ethereum")
    }

    func test_aChainWeDontPriceIsStillNamedAfterTheChain() async {
        let register = Register(
            ids: ["bonk": "bonk"],
            deployed: ["bonk": CoinDeployments(homePlatform: "solana", contracts: ["solana": "So111"])])
        let found = await locator(register, price: #"{"coins":{"coingecko:bonk":{"symbol":"BONK","price":0.00002,"confidence":0.99}}}"#).find("BONK")
        XCTAssertEqual(found?.networkName, "Solana")
    }
}

final class SymbolSpellingTests: XCTestCase {

    private final class RoutingFetcher: DataFetcher, @unchecked Sendable {
        let bodies: [String: String]
        init(_ bodies: [String: String]) { self.bodies = bodies }
        func data(from url: URL, headers: [String: String]) async throws -> Data {
            let s = url.absoluteString.removingPercentEncoding ?? url.absoluteString
            let match = bodies.first { s.contains($0.key) }
            return Data((match?.value ?? #"{"coins":{}}"#).utf8)
        }
    }

    private struct Register: CoinSearchService {
        var ids: [String: String] = [:]
        var deployed: [String: CoinDeployments] = [:]
        var identities: [String: CoinIdentity] = [:]
        func coinId(forSymbol symbol: String) async -> String? { ids[symbol.lowercased()] }
        func deployments(forCoin id: String) async -> CoinDeployments? { deployed[id] }
        func identity(platform: String, contract: String) async -> CoinIdentity? {
            identities[contract.lowercased()]
        }
    }

    private let rocket = "0xae78736cd615f374d3085123a210448e74fc6393"

    private var bodies: [String: String] {
        ["coingecko:rocket-pool-eth": #"{"coins":{"coingecko:rocket-pool-eth":{"symbol":"RETH","price":2902.5,"confidence":0.99}}}"#,
         rocket: #"{"coins":{"ethereum:0xae78736cd615f374d3085123a210448e74fc6393":{"decimals":18,"symbol":"rETH","price":2902.5,"confidence":0.99}}}"#]
    }

    func test_pastingTheAddressKeepsTheContractsOwnCasing() async {
        let register = Register(identities: [rocket: CoinIdentity(id: "rocket-pool-eth",
                                                                  symbol: "RETH")])
        let locator = TokenLocator(fetcher: RoutingFetcher(bodies), search: register)
        let found = await locator.find(rocket)
        XCTAssertEqual(found?.symbol, "rETH", "not RETH")
        XCTAssertEqual(found?.coingeckoId, "rocket-pool-eth", "and it is still identified")
    }

    func test_typingTheTickerBorrowsTheCasingFromTheHomeContract() async {
        let register = Register(
            ids: ["reth": "rocket-pool-eth"],
            deployed: ["rocket-pool-eth": CoinDeployments(homePlatform: "ethereum",
                                                          contracts: ["ethereum": rocket])])
        let locator = TokenLocator(fetcher: RoutingFetcher(bodies), search: register)
        let found = await locator.find("rETH")
        XCTAssertEqual(found?.symbol, "rETH", "priced by id, but spelled by the contract")
        XCTAssertEqual(found?.networkName, "Ethereum")
    }

    func test_aRealRenameStillBeatsTheContract() {
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: "WMATIC", registered: "POL"), "POL")
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: "rETH", registered: "RETH"), "rETH")
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: "wstETH", registered: "WSTETH"), "wstETH")
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: "USDC", registered: "USDC"), "USDC")
    }

    func test_oneSourceMissingFallsBackToTheOther() {
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: "rETH", registered: nil), "rETH")
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: nil, registered: "POL"), "POL")
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: "", registered: "POL"), "POL")
        XCTAssertEqual(TokenLocator.preferredSpelling(onChain: "rETH", registered: ""), "rETH")
    }

    func test_aCoinThatIsItsOwnChainIsUnaffected() async {
        let register = Register(
            ids: ["xmr": "monero"],
            deployed: ["monero": CoinDeployments(homePlatform: nil, contracts: [:])])
        let locator = TokenLocator(
            fetcher: RoutingFetcher(["coingecko:monero": #"{"coins":{"coingecko:monero":{"symbol":"XMR","price":1078.43,"confidence":0.99}}}"#]),
            search: register)
        let found = await locator.find("XMR")
        XCTAssertEqual(found?.symbol, "XMR")
    }
}

final class HyperEVMTests: XCTestCase {

    func test_aPastedHyperEVMAddressIsSearchedAndNamed() {
        let entry = TokenLocator.chains.first { $0.key == "hyperliquid" }
        XCTAssertNotNil(entry, "a HyperEVM address must be probed like any other")
        XCTAssertEqual(entry?.name, "HyperEVM")
        XCTAssertEqual(entry?.chainId, 999)
        XCTAssertEqual(TokenLocator.displayName(forNetwork: "hyperliquid"), "HyperEVM")
        XCTAssertEqual(TokenLocator.networkKey(forDisplayName: "HyperEVM"), "hyperliquid")
    }

    func test_theRegistersHyperEVMPlatformIsNamedProperly() {
        XCTAssertEqual(CoinGeckoSearchService.platformIds["hyperliquid"], "hyperevm")
        XCTAssertEqual(TokenLocator.name(forPlatform: "hyperevm"), "HyperEVM")
        XCTAssertEqual(TokenLocator.networkKey(forPlatform: "hyperevm"), "hyperliquid")
    }

    func test_hypeOffersBothHyperliquidLayers() {
        XCTAssertEqual(TokenLocator.nativeNetworks["hyperliquid"], ["HyperEVM", "Hyperliquid"])
    }

}
