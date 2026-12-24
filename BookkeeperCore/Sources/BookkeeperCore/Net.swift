import Foundation

public enum Net {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var port: Int?
    nonisolated(unsafe) private static var cached: (port: Int?, session: URLSession)?

    public static var torPort: Int? {
        get { lock.withLock { port } }
        set { lock.withLock { port = newValue } }
    }

    public static var throughTor: Bool { torPort != nil }

    public static var timeout: TimeInterval { throughTor ? 45 : 20 }

    public static var session: URLSession {
        lock.withLock {
            if let c = cached, c.port == port { return c.session }
            let s = make(port: port)
            cached = (port, s)
            return s
        }
    }

    public static func make(port: Int?) -> URLSession {
        let config = URLSessionConfiguration.default
        if let port {
            config.connectionProxyDictionary = [
                kCFNetworkProxiesSOCKSEnable as String: 1,
                kCFNetworkProxiesSOCKSProxy as String: "127.0.0.1",
                kCFNetworkProxiesSOCKSPort as String: port,
                kCFStreamPropertySOCKSVersion as String: kCFStreamSocketSOCKSVersion5 as String,
                kCFNetworkProxiesHTTPEnable as String: 0,
                kCFNetworkProxiesHTTPSEnable as String: 0,
                kCFNetworkProxiesProxyAutoConfigEnable as String: 0,
                kCFNetworkProxiesProxyAutoDiscoveryEnable as String: 0,
            ]
            config.waitsForConnectivity = false
        }
        return URLSession(configuration: config)
    }
}
