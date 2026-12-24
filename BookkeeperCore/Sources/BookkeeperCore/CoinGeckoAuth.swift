import Foundation

public struct CoinGeckoAuth: Sendable {
    private let key: @Sendable () -> String?

    public init(key: @escaping @Sendable () -> String? = { nil }) { self.key = key }

    public var headers: [String: String] {
        guard let k = key()?.trimmingCharacters(in: .whitespaces), !k.isEmpty else { return [:] }
        return ["x-cg-demo-api-key": k]
    }
}
