import AppKit
import Combine
import Foundation
import ServiceManagement

/// 线程安全的 App 图标内存缓存，避免列表滚动与搜索时重复磁盘读取
enum AppIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 256
        return c
    }()

    static func icon(forPath path: String?, bundleIdentifier: String? = nil) -> NSImage {
        if let path {
            let key = path as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            if FileManager.default.fileExists(atPath: path) {
                let img = NSWorkspace.shared.icon(forFile: path)
                cache.setObject(img, forKey: key)
                return img
            }
        }
        if let bundleIdentifier {
            let key = "bid:\(bundleIdentifier)" as NSString
            if let cached = cache.object(forKey: key) {
                return cached
            }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
                let img = NSWorkspace.shared.icon(forFile: url.path)
                cache.setObject(img, forKey: key)
                return img
            }
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }
}

struct DockRecentApp: Identifiable, Equatable {
    let id: String
    let guid: Int64?
    let name: String
    let bundleIdentifier: String?
    let appPath: String?
    let isRunning: Bool

    var icon: NSImage {
        AppIconCache.icon(forPath: appPath, bundleIdentifier: bundleIdentifier)
    }
}

struct WhitelistedApp: Identifiable, Codable, Equatable {
    let id: String // lowercased bundleIdentifier or fallback name
    let name: String
    let bundleIdentifier: String?
    let appPath: String?

    var icon: NSImage {
        AppIconCache.icon(forPath: appPath, bundleIdentifier: bundleIdentifier)
    }
}

struct InstalledApp: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let bundleIdentifier: String?
    let appPath: String

    var icon: NSImage {
        AppIconCache.icon(forPath: appPath, bundleIdentifier: bundleIdentifier)
    }
}

@MainActor
final class DockRecentsManager: ObservableObject {
    static let shared = DockRecentsManager()

    @Published private(set) var hasAccessibilityPermission: Bool = false
    @Published private(set) var recentApps: [DockRecentApp] = []
    @Published private(set) var showRecentsEnabled: Bool = true
    @Published private(set) var lastActionMessage: String?
    @Published private(set) var isCleaning: Bool = false
    @Published private(set) var launchAtLoginEnabled: Bool = false
    @Published private(set) var whitelistedApps: [WhitelistedApp] = []
    @Published private(set) var installedApps: [InstalledApp] = []
    @Published private(set) var isScanningInstalledApps: Bool = false

    @Published var autoCleanEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCleanEnabled, forKey: Self.autoCleanKey)
            if !autoCleanEnabled {
                autoCleanTask?.cancel()
            } else {
                refresh()
            }
        }
    }

    @Published var autoCleanDelaySeconds: Double {
        didSet {
            let clamped = min(60.0, max(0.5, autoCleanDelaySeconds))
            if clamped != autoCleanDelaySeconds {
                autoCleanDelaySeconds = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Self.autoCleanDelayKey)
        }
    }

    /// 双击顶部菜单栏图标直接一键清理（默认开启）
    @Published var doubleClickToCleanEnabled: Bool {
        didSet {
            UserDefaults.standard.set(doubleClickToCleanEnabled, forKey: Self.doubleClickToCleanKey)
        }
    }

    /// 打开主窗口时在 Dock 栏显示图标，关闭主窗口后自动隐藏回菜单栏
    @Published var showDockIconWhenWindowOpen: Bool {
        didSet {
            UserDefaults.standard.set(showDockIconWhenWindowOpen, forKey: Self.showDockIconKey)
            onDockIconPolicyChanged?(showDockIconWhenWindowOpen)
        }
    }

    /// 手动启动 App 时是否自动显示主窗口（开机自启始终静默）
    @Published var showMainWindowOnLaunch: Bool {
        didSet {
            UserDefaults.standard.set(showMainWindowOnLaunch, forKey: Self.showWindowOnLaunchKey)
        }
    }

    @Published var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: Self.languageKey)
        }
    }

    var onDockIconPolicyChanged: ((Bool) -> Void)?

    var l10n: L10n {
        L10n(language: appLanguage)
    }

    /// 可清理的已关闭最近应用（已排除白名单）
    var closedRecentApps: [DockRecentApp] {
        recentApps.filter { !$0.isRunning && !isWhitelisted($0) }
    }

    /// 已关闭但处于白名单中的最近应用
    var ignoredClosedRecentApps: [DockRecentApp] {
        recentApps.filter { !$0.isRunning && isWhitelisted($0) }
    }

    var runningRecentApps: [DockRecentApp] {
        recentApps.filter { $0.isRunning }
    }

    private static let dockDomain = "com.apple.dock" as CFString
    private static let recentAppsKey = "recent-apps" as CFString
    private static let showRecentsKey = "show-recents" as CFString
    private static let autoCleanKey = "DockOtter.autoCleanEnabled"
    private static let autoCleanDelayKey = "DockOtter.autoCleanDelaySeconds"
    private static let doubleClickToCleanKey = "DockOtter.doubleClickToCleanEnabled"
    private static let showDockIconKey = "DockOtter.showDockIconWhenWindowOpen"
    private static let showWindowOnLaunchKey = "DockOtter.showMainWindowOnLaunch"
    private static let whitelistKey = "DockOtter.whitelistedApps"
    private static let languageKey = "DockOtter.appLanguage"

    private var workspaceObservers: [NSObjectProtocol] = []
    private var autoCleanTask: Task<Void, Never>?
    private var messageClearTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?

    init() {
        self.autoCleanEnabled = UserDefaults.standard.bool(forKey: Self.autoCleanKey)
        let savedDelay = UserDefaults.standard.double(forKey: Self.autoCleanDelayKey)
        self.autoCleanDelaySeconds = savedDelay > 0 ? savedDelay : 1.5

        if UserDefaults.standard.object(forKey: Self.doubleClickToCleanKey) == nil {
            self.doubleClickToCleanEnabled = true
        } else {
            self.doubleClickToCleanEnabled = UserDefaults.standard.bool(forKey: Self.doubleClickToCleanKey)
        }

        if UserDefaults.standard.object(forKey: Self.showDockIconKey) == nil {
            self.showDockIconWhenWindowOpen = true
        } else {
            self.showDockIconWhenWindowOpen = UserDefaults.standard.bool(forKey: Self.showDockIconKey)
        }

        if UserDefaults.standard.object(forKey: Self.showWindowOnLaunchKey) == nil {
            self.showMainWindowOnLaunch = true
        } else {
            self.showMainWindowOnLaunch = UserDefaults.standard.bool(forKey: Self.showWindowOnLaunchKey)
        }

        if let rawLang = UserDefaults.standard.string(forKey: Self.languageKey),
           let parsedLang = AppLanguage(rawValue: rawLang) {
            self.appLanguage = parsedLang
        } else {
            self.appLanguage = .system
        }

        self.launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
        self.hasAccessibilityPermission = DockAccessibilityRemover.isTrusted()
        self.whitelistedApps = Self.loadWhitelist()

        setupWorkspaceObservers()
        refresh()
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        autoCleanTask?.cancel()
        messageClearTask?.cancel()
        permissionPollTask?.cancel()
    }

    // MARK: - Whitelist Management

    func isWhitelisted(_ app: DockRecentApp) -> Bool {
        let bid = app.bundleIdentifier?.lowercased()
        let path = app.appPath.map(normalizePath)
        let name = app.name.lowercased()

        return whitelistedApps.contains { item in
            let itemBid = item.bundleIdentifier?.lowercased()
            // 双方都有 bundleIdentifier 时，严格以 bundleIdentifier 为准，避免同名不同包误匹配
            if let bid, let itemBid {
                return bid == itemBid
            }
            if let path, let itemPath = item.appPath.map(normalizePath), path == itemPath {
                return true
            }
            return item.name.lowercased() == name
        }
    }

    func addToWhitelist(_ app: DockRecentApp) {
        guard !isWhitelisted(app) else { return }
        let id = (app.bundleIdentifier?.lowercased()) ?? "name:\(app.name.lowercased())"
        let item = WhitelistedApp(
            id: id,
            name: app.name,
            bundleIdentifier: app.bundleIdentifier,
            appPath: app.appPath
        )
        whitelistedApps.append(item)
        saveWhitelist()
        showStatusMessage(l10n.addedToWhitelist(app.name))
    }

    func addAppURLToWhitelist(_ url: URL) {
        let bundle = Bundle(url: url)
        let bid = bundle?.bundleIdentifier
        let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent

        let id = (bid?.lowercased()) ?? "path:\(normalizePath(url.path))"
        if whitelistedApps.contains(where: { $0.id == id }) {
            return
        }

        let item = WhitelistedApp(
            id: id,
            name: displayName,
            bundleIdentifier: bid,
            appPath: url.standardizedFileURL.path
        )
        whitelistedApps.append(item)
        saveWhitelist()
        showStatusMessage(l10n.addedToWhitelist(displayName))
    }

    func removeFromWhitelist(_ item: WhitelistedApp) {
        whitelistedApps.removeAll { $0.id == item.id }
        saveWhitelist()
        showStatusMessage(l10n.removedFromWhitelist(item.name))
    }

    func isInstalledAppWhitelisted(_ app: InstalledApp) -> Bool {
        let bid = app.bundleIdentifier?.lowercased()
        let path = normalizePath(app.appPath)
        let name = app.name.lowercased()

        return whitelistedApps.contains { item in
            let itemBid = item.bundleIdentifier?.lowercased()
            if let bid, let itemBid {
                return bid == itemBid
            }
            if let itemPath = item.appPath.map(normalizePath), path == itemPath {
                return true
            }
            return item.name.lowercased() == name
        }
    }

    func addInstalledAppToWhitelist(_ app: InstalledApp) {
        guard !isInstalledAppWhitelisted(app) else { return }
        let id = (app.bundleIdentifier?.lowercased()) ?? "path:\(normalizePath(app.appPath))"
        let item = WhitelistedApp(
            id: id,
            name: app.name,
            bundleIdentifier: app.bundleIdentifier,
            appPath: app.appPath
        )
        whitelistedApps.insert(item, at: 0)
        saveWhitelist()
        showStatusMessage(l10n.addedToWhitelist(app.name))
    }

    func loadInstalledApps(force: Bool = false) {
        if !force && !installedApps.isEmpty { return }
        guard !isScanningInstalledApps else { return }
        isScanningInstalledApps = true

        Task.detached(priority: .userInitiated) {
            let scanned = Self.scanSystemInstalledApps()
            await MainActor.run {
                self.installedApps = scanned
                self.isScanningInstalledApps = false
            }
        }
    }

    private nonisolated static func scanSystemInstalledApps() -> [InstalledApp] {
        let fm = FileManager.default
        let homeApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        let searchDirs = [
            "/Applications",
            homeApps,
            "/System/Applications",
            "/System/Applications/Utilities"
        ]

        var seenIds = Set<String>()
        var results: [InstalledApp] = []

        for dir in searchDirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let fullPath = (dir as NSString).appendingPathComponent(item)
                let url = URL(fileURLWithPath: fullPath).standardizedFileURL
                let bundle = Bundle(url: url)
                let bid = bundle?.bundleIdentifier
                let rawName = fm.displayName(atPath: url.path)
                let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName

                let dedupeKey = (bid?.lowercased()) ?? url.path.lowercased()
                guard !seenIds.contains(dedupeKey) else { continue }
                seenIds.insert(dedupeKey)

                results.append(
                    InstalledApp(
                        id: dedupeKey,
                        name: name,
                        bundleIdentifier: bid,
                        appPath: url.path
                    )
                )
            }
        }

        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func saveWhitelist() {
        if let data = try? JSONEncoder().encode(whitelistedApps) {
            UserDefaults.standard.set(data, forKey: Self.whitelistKey)
        }
    }

    private static func loadWhitelist() -> [WhitelistedApp] {
        guard let data = UserDefaults.standard.data(forKey: Self.whitelistKey),
              let decoded = try? JSONDecoder().decode([WhitelistedApp].self, from: data) else {
            return []
        }
        return decoded
    }

    // MARK: - Accessibility Permission

    func checkAccessibilityPermission() {
        let trusted = DockAccessibilityRemover.isTrusted()
        let becameTrusted = trusted && !hasAccessibilityPermission
        hasAccessibilityPermission = trusted

        if trusted {
            permissionPollTask?.cancel()
            permissionPollTask = nil
            if becameTrusted || recentApps.isEmpty {
                refresh()
            }
        } else {
            autoCleanTask?.cancel()
        }
    }

    func requestAccessibilityPermission() {
        DockAccessibilityRemover.openAccessibilitySettings()
        startPermissionPolling(maxSeconds: 120)
    }

    /// 仅在主动引导授权后有限轮询（默认最多 2 分钟），超时自动停止以保持后台 0 唤醒
    private func startPermissionPolling(maxSeconds: Int = 120) {
        permissionPollTask?.cancel()
        let maxIterations = max(1, Int(Double(maxSeconds) / 1.5))
        permissionPollTask = Task { @MainActor [weak self] in
            for _ in 0..<maxIterations {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard !Task.isCancelled, let self else { return }
                if DockAccessibilityRemover.isTrusted() {
                    self.hasAccessibilityPermission = true
                    self.permissionPollTask = nil
                    self.refresh()
                    return
                }
            }
            self?.permissionPollTask = nil
        }
    }

    // MARK: - Launch at Login

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            showStatusMessage(launchAtLoginEnabled ? l10n.msgLoginOn : l10n.msgLoginOff)
        } catch {
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            showStatusMessage(l10n.msgLoginFailed)
        }
    }

    // MARK: - Workspace Observers

    private func setupWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter

        let terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 450_000_000)
                self.refresh()
                if self.autoCleanEnabled && self.hasAccessibilityPermission {
                    self.scheduleAutoClean()
                }
            }
        }

        let launchObserver = center.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 350_000_000)
                self.refresh()
            }
        }

        workspaceObservers = [terminateObserver, launchObserver]
    }

    private func scheduleAutoClean() {
        autoCleanTask?.cancel()
        let delay = max(0.5, autoCleanDelaySeconds)
        autoCleanTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.autoCleanEnabled, self.hasAccessibilityPermission else { return }
            self.refresh()
            if !self.closedRecentApps.isEmpty {
                self.cleanAllClosedApps(silentIfEmpty: true)
            }
        }
    }

    // MARK: - Read Dock Recent Apps (Read-Only)

    func refresh() {
        hasAccessibilityPermission = DockAccessibilityRemover.isTrusted()
        CFPreferencesAppSynchronize(Self.dockDomain)
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)

        if let showValue = CFPreferencesCopyAppValue(Self.showRecentsKey, Self.dockDomain) as? Bool {
            showRecentsEnabled = showValue
        } else if let showNum = CFPreferencesCopyAppValue(Self.showRecentsKey, Self.dockDomain) as? NSNumber {
            showRecentsEnabled = showNum.boolValue
        } else {
            showRecentsEnabled = true
        }

        let runningSet = currentRunningAppMatchers()

        // 已授权辅助功能时，优先直接读取 Dock 实时 AX 树（所见即所得，彻底消除 cfprefsd 缓存滞后导致角标不归零的问题）
        if hasAccessibilityPermission, let liveApps = DockAccessibilityRemover.fetchLiveRecentApps() {
            recentApps = liveApps.map { app in
                let isRunningById = app.bundleIdentifier.map { runningSet.bundleIds.contains($0.lowercased()) } ?? false
                let isRunningByPath = app.appPath.map { runningSet.paths.contains(normalizePath($0)) } ?? false
                // 只要 Dock 标记运行中，或系统进程表里进程仍在运行，均视为运行中保留
                let isStillRunning = app.isRunning || isRunningById || isRunningByPath
                return DockRecentApp(
                    id: app.id,
                    guid: app.guid,
                    name: app.name,
                    bundleIdentifier: app.bundleIdentifier,
                    appPath: app.appPath,
                    isRunning: isStillRunning
                )
            }
            return
        }

        let rawEntries = readRawRecentAppEntries()
        recentApps = rawEntries.enumerated().map { index, entry in
            parseEntry(entry, index: index, runningSet: runningSet)
        }
    }

    private func readRawRecentAppEntries() -> [[String: Any]] {
        guard let raw = CFPreferencesCopyAppValue(Self.recentAppsKey, Self.dockDomain) as? [[String: Any]] else {
            return []
        }
        return raw
    }

    private struct RunningAppMatchers {
        let bundleIds: Set<String>
        let paths: Set<String>
    }

    private func currentRunningAppMatchers() -> RunningAppMatchers {
        var bundleIds = Set<String>()
        var paths = Set<String>()

        // 只要进程尚未彻底退出（无论 .regular 还是 .accessory），macOS Dock 右键菜单都只提供「退出/强制退出」而不提供「从程序坞中移除」，
        // 因此必须跳过所有仍在运行的进程，避免弹开无效菜单。
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            if let bid = app.bundleIdentifier?.lowercased() {
                bundleIds.insert(bid)
            }
            if let path = app.bundleURL?.standardizedFileURL.path {
                paths.insert(normalizePath(path))
            }
        }

        return RunningAppMatchers(bundleIds: bundleIds, paths: paths)
    }

    private func normalizePath(_ path: String) -> String {
        var normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized.lowercased()
    }

    private func parseEntry(_ entry: [String: Any], index: Int, runningSet: RunningAppMatchers) -> DockRecentApp {
        let guid = (entry["GUID"] as? NSNumber)?.int64Value
        let tileData = entry["tile-data"] as? [String: Any]
        let label = (tileData?["file-label"] as? String) ?? "Unknown App"
        let bundleId = tileData?["bundle-identifier"] as? String

        var appPath: String?
        if let fileData = tileData?["file-data"] as? [String: Any],
           let urlString = fileData["_CFURLString"] as? String,
           let url = URL(string: urlString) {
            appPath = url.standardizedFileURL.path
        }

        let isRunningById = bundleId.map { runningSet.bundleIds.contains($0.lowercased()) } ?? false
        let isRunningByPath = appPath.map { runningSet.paths.contains(normalizePath($0)) } ?? false
        let isRunning = isRunningById || isRunningByPath

        let id: String
        if let guid {
            id = "guid-\(guid)"
        } else if let bundleId {
            id = "bid-\(bundleId)-\(index)"
        } else {
            id = "idx-\(index)-\(label)"
        }

        return DockRecentApp(
            id: id,
            guid: guid,
            name: label,
            bundleIdentifier: bundleId,
            appPath: appPath,
            isRunning: isRunning
        )
    }

    // MARK: - Zero-Flicker Accessibility Clean Actions

    func cleanAllClosedApps(silentIfEmpty: Bool = false) {
        checkAccessibilityPermission()
        guard hasAccessibilityPermission else {
            showStatusMessage(l10n.msgNeedAccessibility)
            requestAccessibilityPermission()
            return
        }
        guard !isCleaning else { return }

        refresh()
        let targets = closedRecentApps

        guard !targets.isEmpty else {
            if !silentIfEmpty {
                showStatusMessage(l10n.msgCleanEmpty)
            }
            return
        }

        performAccessibilityRemoval(targets) { [weak self] removedCount in
            guard let self else { return }
            if removedCount > 0 {
                self.showStatusMessage(self.l10n.removedCountMessage(removedCount))
            } else {
                self.showStatusMessage(self.l10n.msgCleanFailed)
            }
        }
    }

    func removeSingleApp(_ target: DockRecentApp) {
        checkAccessibilityPermission()
        guard hasAccessibilityPermission else {
            showStatusMessage(l10n.msgNeedAccessibility)
            requestAccessibilityPermission()
            return
        }
        guard !isCleaning else { return }

        performAccessibilityRemoval([target]) { [weak self] removedCount in
            guard let self else { return }
            if removedCount > 0 {
                self.showStatusMessage(self.l10n.removedSingleMessage(target.name))
            } else {
                self.showStatusMessage(self.l10n.removeFailedSingle(target.name))
            }
        }
    }

    private func performAccessibilityRemoval(_ targets: [DockRecentApp], completion: @escaping @MainActor (Int) -> Void) {
        isCleaning = true

        Task.detached(priority: .userInitiated) {
            let removedCount = DockAccessibilityRemover.removeRecentApps(targets)
            try? await Task.sleep(nanoseconds: 180_000_000)
            await MainActor.run {
                self.isCleaning = false
                self.refresh()
                completion(removedCount)
            }
            // 二次复核，确保 Dock 收起动画结束后角标与列表 100% 同步归零
            try? await Task.sleep(nanoseconds: 350_000_000)
            await MainActor.run {
                self.refresh()
            }
        }
    }

    private func showStatusMessage(_ message: String) {
        lastActionMessage = message
        messageClearTask?.cancel()
        messageClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            self?.lastActionMessage = nil
        }
    }
}
