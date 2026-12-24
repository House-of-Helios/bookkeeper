import Foundation

public actor CoinGeckoLimiter {
    public static let shared = CoinGeckoLimiter()

    private let capacity: Double
    private let refillPerSec: Double
    private var tokens: Double
    private var last: Date

    public init(capacity: Double = 8, perMinute: Double = 25) {
        self.capacity = capacity
        self.refillPerSec = perMinute / 60
        self.tokens = capacity
        self.last = Date()
    }

    public func pace() async {
        refill()
        if tokens >= 1 { tokens -= 1; return }
        let waitSec = (1 - tokens) / refillPerSec
        try? await Task.sleep(nanoseconds: UInt64(waitSec * 1_000_000_000))
        refill()
        tokens = max(0, tokens - 1)
    }

    private func refill() {
        let now = Date()
        tokens = min(capacity, tokens + now.timeIntervalSince(last) * refillPerSec)
        last = now
    }
}
