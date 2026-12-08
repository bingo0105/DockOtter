import AppKit
import Foundation

// MARK: - Path Normalization

public enum PathNormalizer {
    public static func normalize(_ path: String) -> String {
        var result = URL(fileURLWithPath: path).standardizedFileURL.path
        while result.count > 1 && result.hasSuffix("/") {
            result.removeLast()
        }
        return result.lowercased()
    }
}

// MARK: - Semantic Version Comparison

public enum VersionComparator {
    public static func clean(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
        return trimmed.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? trimmed
    }

    public static func isNewer(remote: String, local: String) -> Bool {
        let rParts = clean(remote).split(separator: ".").map { Int($0) ?? 0 }
        let lParts = clean(local).split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(rParts.count, lParts.count) {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }

    public static func isTrustedGitHubURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host.hasSuffix(".github.com")
            || host.hasSuffix(".githubusercontent.com")
    }
}

// MARK: - Thread-Safe App Metadata & Icon Cache

public enum AppMetadataCache {
    private static let iconCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 256
        return c
    }()

    private static let bundleIdCache: NSCache<NSString, NSString> = {
        let c = NSCache<NSString, NSString>()
        c.countLimit = 256
        return c
    }()

    private static let sentinelMissing = "__NONE__" as NSString

    public static func bundleIdentifier(forAppURL url: URL) -> String? {
        let key = url.standardizedFileURL.path as NSString
        if let cached = bundleIdCache.object(forKey: key) {
            return cached == sentinelMissing ? nil : (cached as String)
        }
        let bid = Bundle(url: url)?.bundleIdentifier
        bundleIdCache.setObject((bid as NSString?) ?? sentinelMissing, forKey: key)
        return bid
    }

    public static func icon(forPath path: String?, bundleIdentifier: String? = nil) -> NSImage {
        if let path {
            let key = path as NSString
            if let cached = iconCache.object(forKey: key) { return cached }
            if FileManager.default.fileExists(atPath: path) {
                let img = NSWorkspace.shared.icon(forFile: path)
                iconCache.setObject(img, forKey: key)
                return img
            }
        }
        if let bundleIdentifier {
            let key = "bid:\(bundleIdentifier)" as NSString
            if let cached = iconCache.object(forKey: key) { return cached }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
                let img = NSWorkspace.shared.icon(forFile: url.path)
                iconCache.setObject(img, forKey: key)
                return img
            }
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}

// MARK: - Unified App Identity & Models

public protocol AppIdentifiable {
    var name: String { get }
    var bundleIdentifier: String? { get }
    var appPath: String? { get }
}

public extension AppIdentifiable {
    var icon: NSImage {
        AppMetadataCache.icon(forPath: appPath, bundleIdentifier: bundleIdentifier)
    }
}

public struct DockRecentApp: Identifiable, Equatable, Sendable, AppIdentifiable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let appPath: String?
    public let isRunning: Bool

    public init(id: String, name: String, bundleIdentifier: String?, appPath: String?, isRunning: Bool) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.appPath = appPath
        self.isRunning = isRunning
    }
}

public struct WhitelistedApp: Identifiable, Codable, Equatable, Sendable, AppIdentifiable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let appPath: String?

    public init(id: String, name: String, bundleIdentifier: String?, appPath: String?) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.appPath = appPath
    }
}

public struct InstalledApp: Identifiable, Equatable, Sendable, AppIdentifiable {
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let appPath: String?

    public init(id: String, name: String, bundleIdentifier: String?, appPath: String) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.appPath = appPath
    }
}

// MARK: - O(1) Whitelist Hash Index

public struct WhitelistIndex: Sendable {
    private let bundleIds: Set<String>
    private let fallbackPaths: Set<String>
    private let fallbackNames: Set<String>

    public init(items: [WhitelistedApp]) {
        var bids = Set<String>()
        var paths = Set<String>()
        var names = Set<String>()
        for item in items {
            if let bid = item.bundleIdentifier?.lowercased() {
                bids.insert(bid)
            } else {
                if let p = item.appPath { paths.insert(PathNormalizer.normalize(p)) }
                names.insert(item.name.lowercased())
            }
        }
        self.bundleIds = bids
        self.fallbackPaths = paths
        self.fallbackNames = names
    }

    /// 双方均有 bundleIdentifier 时严格按 bundleIdentifier 匹配（O(1)），防止同名不同包误判
    public func contains(_ app: some AppIdentifiable) -> Bool {
        if let bid = app.bundleIdentifier?.lowercased() {
            if bundleIds.contains(bid) { return true }
            if let path = app.appPath, fallbackPaths.contains(PathNormalizer.normalize(path)) { return true }
            return false
        }
        if let path = app.appPath, fallbackPaths.contains(PathNormalizer.normalize(path)) { return true }
        return fallbackNames.contains(app.name.lowercased())
    }
}
