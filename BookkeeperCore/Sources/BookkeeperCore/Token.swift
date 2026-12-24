import Foundation

public enum TokenKind: String, Codable, Sendable {
    case stablecoin
    case ethFamily
    case other
}

public struct Token: Identifiable, Hashable, Sendable {
    public var id: String {
        if let ca = contractAddress, let chain { return "\(ca)@\(chain.rawValue)" }
        if let ca = contractAddress, let net = llamaNetwork { return "\(ca)@\(net)" }
        if let cg = coingeckoId { return "\(cg)@\(manualNetwork ?? "manual")" }
        return "\(symbol)@unknown"
    }

    public let symbol: String
    public let name: String
    public let decimals: Int
    public let chain: Chain?
    public let contractAddress: String?
    public let coingeckoId: String?
    public let kind: TokenKind
    public let colorHex: String
    public let manualNetwork: String?

    public let llamaNetwork: String?

    public init(symbol: String, name: String, decimals: Int, chain: Chain?,
                contractAddress: String?, coingeckoId: String?,
                kind: TokenKind, colorHex: String, manualNetwork: String? = nil,
                llamaNetwork: String? = nil) {
        self.symbol = symbol
        self.name = name
        self.decimals = decimals
        self.chain = chain
        self.contractAddress = contractAddress
        self.coingeckoId = coingeckoId
        self.kind = kind
        self.colorHex = colorHex
        self.manualNetwork = manualNetwork
        self.llamaNetwork = llamaNetwork
    }
}
