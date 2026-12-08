import XCTest
@testable import DockOtterCore

final class DockOtterCoreTests: XCTestCase {
    func testVersionComparison() {
        XCTAssertTrue(VersionComparator.isNewer(remote: "v1.1.2", local: "1.1.1"))
        XCTAssertTrue(VersionComparator.isNewer(remote: "2.0.0", local: "1.9.9"))
        XCTAssertTrue(VersionComparator.isNewer(remote: "v1.2", local: "1.1.9"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "v1.1.2", local: "1.1.2"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "v1.1.2-beta.1", local: "1.1.2"))
        XCTAssertFalse(VersionComparator.isNewer(remote: "1.0.9", local: "1.1.0"))
    }

    func testTrustedGitHubURLs() {
        XCTAssertTrue(VersionComparator.isTrustedGitHubURL(URL(string: "https://github.com/bingo0105/DockOtter")!))
        XCTAssertTrue(VersionComparator.isTrustedGitHubURL(URL(string: "https://objects.githubusercontent.com/file.dmg")!))
        XCTAssertFalse(VersionComparator.isTrustedGitHubURL(URL(string: "http://github.com/bingo0105/DockOtter")!))
        XCTAssertFalse(VersionComparator.isTrustedGitHubURL(URL(string: "https://evil-github.com/file.dmg")!))
    }

    func testPathNormalizer() {
        XCTAssertEqual(
            PathNormalizer.normalize("/Applications/Xcode.app/"),
            PathNormalizer.normalize("/applications/xcode.app")
        )
    }

    func testWhitelistIndexStrictBundleIDMatching() {
        let wl = WhitelistIndex(items: [
            WhitelistedApp(id: "com.apple.dt.xcode", name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", appPath: "/Applications/Xcode.app")
        ])

        let sameApp = DockRecentApp(id: "1", name: "Xcode", bundleIdentifier: "com.apple.dt.Xcode", appPath: "/Applications/Xcode.app", isRunning: false)
        let sameNameDifferentBundle = DockRecentApp(id: "2", name: "Xcode", bundleIdentifier: "com.apple.dt.XcodeBeta", appPath: "/Applications/Xcode-beta.app", isRunning: false)

        XCTAssertTrue(wl.contains(sameApp))
        XCTAssertFalse(wl.contains(sameNameDifferentBundle))
    }
}
