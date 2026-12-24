import Foundation

public struct ManualHolding: Sendable, Equatable {
    public let walletId: String
    public let symbol: String
    public let amount: Decimal

    public let network: String?
    public let contractAddress: String?
    public let coingeckoId: String?
    public let networkName: String

    public init(walletId: String, symbol: String, amount: Decimal,
                network: String? = nil, contractAddress: String? = nil,
                coingeckoId: String? = nil, networkName: String = "") {
        self.walletId = walletId
        self.symbol = symbol
        self.amount = amount
        self.network = network
        self.contractAddress = contractAddress
        self.coingeckoId = coingeckoId
        self.networkName = networkName
    }

    public var isContractBased: Bool { network != nil && contractAddress != nil }
}
