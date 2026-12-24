import Foundation

public protocol DataFetcher: Sendable {
    func data(from url: URL, headers: [String: String]) async throws -> Data
    func freshData(from url: URL, headers: [String: String]) async throws -> Data
    func postJSON(to url: URL, body: Data, headers: [String: String]) async throws -> Data
}

public extension DataFetcher {
    func freshData(from url: URL, headers: [String: String]) async throws -> Data {
        try await data(from: url, headers: headers)
    }

    func postJSON(to url: URL, body: Data, headers: [String: String]) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = Net.timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        let (data, response) = try await Net.session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse, userInfo: [NSURLErrorFailingURLErrorKey: url])
        }
        return data
    }
}

public struct URLSessionFetcher: DataFetcher {
    public init() {}

    public func data(from url: URL, headers: [String: String]) async throws -> Data {
        try await fetch(url, headers: headers, cachePolicy: .useProtocolCachePolicy)
    }

    public func freshData(from url: URL, headers: [String: String]) async throws -> Data {
        try await fetch(url, headers: headers, cachePolicy: .reloadIgnoringLocalCacheData)
    }

    private func fetch(_ url: URL, headers: [String: String],
                       cachePolicy: URLRequest.CachePolicy) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = cachePolicy
        request.timeoutInterval = Net.timeout
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }
        let (data, response) = try await Net.session.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode) else {
            throw URLError(.badServerResponse,
                           userInfo: [NSURLErrorFailingURLErrorKey: url])
        }
        return data
    }
}
