import Foundation

public enum TokenClassifier {

    public static func normalize(_ symbol: String) -> String {
        symbol.uppercased().filter { $0.isLetter || $0.isNumber }
    }

    static let ethSuffixes = [
        "WSTETH", "SFRXETH", "AMPHRETH", "ANKRETH", "RSWETH", "UNIETH", "WBETH",
        "PUFETH", "WEETH", "EZETH", "RSETH", "FRXETH", "CBETH", "SWETH", "OSETH",
        "LSETH", "RETH", "STETH", "OETH", "METH", "EETH", "ETHX"
    ]

    static let ethExact: Set<String> = ["ETH", "WETH", "ETH2"]

    static let stableSuffixes = [
        "CRVUSD", "PYUSD", "FDUSD", "RLUSD", "DEUSD", "ALUSD", "LUSD", "TUSD",
        "USDC", "USDT", "USDE", "USDS", "USDP", "USDX", "USDY", "USDM", "USDA",
        "USND", "USD0", "SUSD", "FRAX", "DOLA", "BOLD", "GHO", "DAI", "MIM"
    ]

    public static func kind(for symbol: String) -> TokenKind {
        let s = normalize(symbol)
        guard !s.isEmpty else { return .other }
        if ethExact.contains(s) { return .ethFamily }
        if ethSuffixes.contains(where: { s.hasSuffix($0) }) { return .ethFamily }
        if stableSuffixes.contains(where: { s.hasSuffix($0) }) { return .stablecoin }
        return .other
    }
}
