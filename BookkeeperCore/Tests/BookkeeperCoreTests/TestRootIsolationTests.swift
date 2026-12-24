import XCTest
@testable import BookkeeperCore

final class TestRootIsolationTests: XCTestCase {

    func test_underTestTheLiveRootIsNotTheDefault() {
        XCTAssertNotEqual(DataRoot.url.standardizedFileURL.path,
                          DataRoot.defaultURL.standardizedFileURL.path)
    }

    func test_underTestTheLiveRootIsATemporaryFolder() {
        let tmp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        XCTAssertTrue(DataRoot.url.resolvingSymlinksInPath().path.hasPrefix(tmp),
                      "live root under test is \(DataRoot.url.path)")
    }

    func test_theDebugLogWritesIntoTheTestRoot() throws {
        BookkeeperLog.note("🧪 isolation probe")
        let log = DataRoot.url.appendingPathComponent("debug.log")
        let text = try String(contentsOf: log, encoding: .utf8)
        XCTAssertTrue(text.contains("🧪 isolation probe"))
    }
}
