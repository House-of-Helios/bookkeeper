import CryptoKit
import Foundation

public struct ReleaseFeed: Sendable {
    public static let repo = "House-of-Helios/bookkeeper"
    public static let publicKeyBase64 = "33PFa6XAHqviJnVEU7Mo0yOKdUx+mpMo48E25UgdENY="

    public var feedURL: URL
    public var downloadBase: URL
    public var publicKey: Curve25519.Signing.PublicKey
    public var session: URLSession

    public init(feedURL: URL = URL(string: "https://github.com/\(repo)/releases/latest/download/appcast.json")!,
                downloadBase: URL = URL(string: "https://github.com/\(repo)/releases/download")!,
                publicKey: Curve25519.Signing.PublicKey = try! .init(rawRepresentation: Data(base64Encoded: publicKeyBase64)!),
                session: URLSession = Net.session) {
        self.feedURL = feedURL; self.downloadBase = downloadBase
        self.publicKey = publicKey; self.session = session
    }

    public func check(current: String) async -> UpdateChecker.Status {
        guard let (data, response) = try? await session.data(from: feedURL) else {
            return .offline(why: "Couldn't reach GitHub (\(Self.repo)).")
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            return .offline(why: http.statusCode == 404
                ? "GitHub has no published release of \(Self.repo) yet (or the repository is private)."
                : "GitHub answered \(http.statusCode) for the update feed.")
        }
        guard let info = try? JSONDecoder().decode(UpdateInfo.self, from: data) else {
            return .unreadableFeed(path: feedURL.absoluteString)
        }
        return UpdateChecker.isNewer(info.version, than: current)
            ? .available(info) : .upToDate(current: current, published: info.version)
    }

    public enum Failure: Error, Equatable, CustomStringConvertible {
        case unsigned, badName, download(String), fingerprint, signature, unpack
        public var description: String {
            switch self {
            case .unsigned: return "The update carries no signature, so it wasn't installed."
            case .badName: return "The update named a file that isn't a plain zip."
            case .download(let why): return "Couldn't download the update: \(why)"
            case .fingerprint: return "The download didn't match its fingerprint, so it wasn't installed."
            case .signature: return "The update's signature didn't check out, so it wasn't installed."
            case .unpack: return "Couldn't unpack the update."
            }
        }
    }

    public func verifies(version: String, sha256: String, signature: String) -> Bool {
        guard let sig = Data(base64Encoded: signature) else { return false }
        return publicKey.isValidSignature(sig, for: Data("\(version)\n\(sha256.lowercased())".utf8))
    }

    public func fetch(_ u: UpdateInfo, into workDir: URL) async throws -> URL {
        guard let sha = u.sha256?.lowercased(), let sig = u.signature else { throw Failure.unsigned }
        guard verifies(version: u.version, sha256: sha, signature: sig) else { throw Failure.signature }
        let name = u.file ?? "Bookkeeper.zip"
        guard name.range(of: "^[A-Za-z0-9._-]+\\.zip$", options: .regularExpression) != nil else { throw Failure.badName }

        let fm = FileManager.default
        try? fm.removeItem(at: workDir)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let url = downloadBase.appendingPathComponent("v\(u.version)").appendingPathComponent(name)
        let data: Data
        do {
            let (d, response) = try await session.data(from: url)
            if let http = response as? HTTPURLResponse, http.statusCode != 200 { throw Failure.download("HTTP \(http.statusCode)") }
            data = d
        } catch let f as Failure { throw f } catch { throw Failure.download(error.localizedDescription) }

        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == sha else { throw Failure.fingerprint }
        let zip = workDir.appendingPathComponent(name)
        try data.write(to: zip)

        let out = workDir.appendingPathComponent("unpacked", isDirectory: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-x", "-k", zip.path, out.path]
        try p.run(); p.waitUntilExit()
        try? fm.removeItem(at: zip)
        guard p.terminationStatus == 0 else { throw Failure.unpack }
        return out
    }
}
