import AppKit
import Combine
import DockOtterCore
import Foundation
import ServiceManagement

@MainActor
final class DockRecentsManager: ObservableObject {
    static let shared = DockRecentsManager()

    @Published private(set) var hasAccessibilityPermission = false
    @Published private(set) var recentApps: [DockRecentApp] = []
    @Published private(set) var showRecentsEnabled = true
    @Published private(set) var lastActionMessage: String?
    @Published private(set) var isCleaning = false
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var whitelistedApps: [WhitelistedApp] = [] {
        didSet { whitelistIndex = WhitelistIndex(items: whitelistedApps) }
    }
    @Published private(set) var installedApps: [InstalledApp] = []
    @Published private(set) var isScanningInstalledApps = false

    @Published var autoCleanEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCleanEnabled, forKey: Keys.autoClean)
            if autoCleanEnabled { refresh() } else { autoCleanTask?.cancel() }
        }
    }

    @Published var autoCleanDelaySeconds: Double {
        didSet {
            let clamped = min(60.0, max(0.5, autoCleanDelaySeconds))
            if clamped != autoCleanDelaySeconds { autoCleanDelaySeconds = clamped; return }
            UserDefaults.standard.set(clamped, forKey: Keys.autoCleanDelay)
        }
    }

    @Published var doubleClickToCleanEnabled: Bool {
        didSet { UserDefaults.standard.set(doubleClickToCleanEnabled, forKey: Keys.doubleClick) }
    }

    @Published var showDockIconWhenWindowOpen: Bool {
        didSet {
            UserDefaults.standard.set(showDockIconWhenWindowOpen, forKey: Keys.showDockIcon)
            onDockIconPolicyChanged?(showDockIconWhenWindowOpen)
        }
    }

    @Published var showMainWindowOnLaunch: Bool {
        didSet { UserDefaults.standard.set(showMainWindowOnLaunch, forKey: Keys.showWindowOnLaunch) }
    }

    @Published var appLanguage: AppLanguage {
        didSet { UserDefaults.standard.set(appLanguage.rawValue, forKey: Keys.language) }
    }

    var onDockIconPolicyChanged: ((Bool) -> Void)?
    var l10n: L10n { L10n(language: appLanguage) }
    var closedRecentApps: [DockRecentApp] { recentApps.filter { !$0.isRunning && !whitelistIndex.contains($0) } }
    var ignoredClosedRecentApps: [DockRecentApp] { recentApps.filter { !$0.isRunning && whitelistIndex.contains($0) } }
    var runningRecentApps: [DockRecentApp] { recentApps.filter(\.isRunning) }

    private enum Keys {
        static let dockDomain = "com.apple.dock" as CFString
        static let recentApps = "recent-apps" as CFString
        static let showRecents = "show-recents" as CFString
        static let autoClean = "DockOtter.autoCleanEnabled"
        static let autoCleanDelay = "DockOtter.autoCleanDelaySeconds"
        static let doubleClick = "DockOtter.doubleClickToCleanEnabled"
        static let showDockIcon = "DockOtter.showDockIconWhenWindowOpen"
        static let showWindowOnLaunch = "DockOtter.showMainWindowOnLaunch"
        static let whitelist = "DockOtter.whitelistedApps"
        static let language = "DockOtter.appLanguage"
    }

    private var whitelistIndex = WhitelistIndex(items: [])
    private var workspaceObservers: [NSObjectProtocol] = []
    private var autoCleanTask: Task<Void, Never>?
    private var messageClearTask: Task<Void, Never>?
    private var permissionPollTask: Task<Void, Never>?

    init() {
        let ud = UserDefaults.standard
        self.autoCleanEnabled = ud.bool(forKey: Keys.autoClean)
        let savedDelay = ud.double(forKey: Keys.autoCleanDelay)
        self.autoCleanDelaySeconds = savedDelay > 0 ? savedDelay : 1.5
        self.doubleClickToCleanEnabled = ud.object(forKey: Keys.doubleClick) as? Bool ?? true
        self.showDockIconWhenWindowOpen = ud.object(forKey: Keys.showDockIcon) as? Bool ?? true
        self.showMainWindowOnLaunch = ud.object(forKey: Keys.showWindowOnLaunch) as? Bool ?? true
        self.appLanguage = ud.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .system
        self.launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
        self.hasAccessibilityPermission = DockAccessibilityRemover.isTrusted()
        if let data = ud.data(forKey: Keys.whitelist),
           let decoded = try? JSONDecoder().decode([WhitelistedApp].self, from: data) {
            self.whitelistedApps = decoded
            self.whitelistIndex = WhitelistIndex(items: decoded)
        }
        setupWorkspaceObservers()
        refresh()
    }

    deinit {
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        autoCleanTask?.cancel()
        messageClearTask?.cancel()
        permissionPollTask?.cancel()
    }

    // MARK: - O(1) Whitelist Operations

    func isWhitelisted(_ app: some AppIdentifiable) -> Bool {
        whitelistIndex.contains(app)
    }

    func addToWhitelist(_ app: some AppIdentifiable) {
        guard !whitelistIndex.contains(app) else { return }
        let id = app.bundleIdentifier?.lowercased()
            ?? app.appPath.map { "path:\(PathNormalizer.normalize($0))" }
            ?? "name:\(app.name.lowercased())"
        whitelistedApps.insert(
            WhitelistedApp(id: id, name: app.name, bundleIdentifier: app.bundleIdentifier, appPath: app.appPath),
            at: 0
        )
        saveWhitelist()
        showStatusMessage(l10n.whitelisted(app.name))
    }

    func addAppURLToWhitelist(_ url: URL) {
        let bid = AppMetadataCache.bundleIdentifier(forAppURL: url)
        let rawName = FileManager.default.displayName(atPath: url.path)
        let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
        addToWhitelist(InstalledApp(id: bid ?? url.path, name: name, bundleIdentifier: bid, appPath: url.standardizedFileURL.path))
    }

    func removeFromWhitelist(_ item: WhitelistedApp) {
        whitelistedApps.removeAll { $0.id == item.id }
        saveWhitelist()
        showStatusMessage(l10n.unwhitelisted(item.name))
    }

    func loadInstalledApps(force: Bool = false) {
        guard (force || installedApps.isEmpty), !isScanningInstalledApps else { return }
        isScanningInstalledApps = true
        Task.detached(priority: .userInitiated) {
            let scanned = Self.scanSystemInstalledApps()
            await MainActor.run {
                self.installedApps = scanned
                self.isScanningInstalledApps = false
            }
        }
    }

    private func saveWhitelist() {
        if let data = try? JSONEncoder().encode(whitelistedApps) {
            UserDefaults.standard.set(data, forKey: Keys.whitelist)
        }
    }

    private nonisolated static func scanSystemInstalledApps() -> [InstalledApp] {
        let fm = FileManager.default
        let dirs = [
            "/Applications",
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path,
            "/System/Applications",
            "/System/Applications/Utilities"
        ]
        var seen = Set<String>()
        var results: [InstalledApp] = []

        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let url = URL(fileURLWithPath: (dir as NSString).appendingPathComponent(item)).standardizedFileURL
                let bid = AppMetadataCache.bundleIdentifier(forAppURL: url)
                let key = bid?.lowercased() ?? url.path.lowercased()
                guard seen.insert(key).inserted else { continue }
                let rawName = fm.displayName(atPath: url.path)
                let name = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName
                results.append(InstalledApp(id: key, name: name, bundleIdentifier: bid, appPath: url.path))
            }
        }
        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Permissions & Login Item

    func checkAccessibilityPermission() {
        let trusted = DockAccessibilityRemover.isTrusted()
        let becameTrusted = trusted && !hasAccessibilityPermission
        hasAccessibilityPermission = trusted
        if trusted {
            permissionPollTask?.cancel()
            permissionPollTask = nil
            if becameTrusted || recentApps.isEmpty { refresh() }
        } else {
            autoCleanTask?.cancel()
        }
    }

    func requestAccessibilityPermission() {
        DockAccessibilityRemover.openAccessibilitySettings()
        permissionPollTask?.cancel()
        permissionPollTask = Task { @MainActor [weak self] in
            for _ in 0..<80 { // 最多轮询 2 分钟，超时自动休眠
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

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            showStatusMessage(launchAtLoginEnabled ? l10n.msgLoginOn : l10n.msgLoginOff)
        } catch {
            launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
            showStatusMessage(l10n.msgLoginFailed)
        }
    }

    // MARK: - Refresh & Observers

    private func setupWorkspaceObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let onTerminate = nc.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                try? await Task.sleep(nanoseconds: 450_000_000)
                self.refresh()
                if self.autoCleanEnabled && self.hasAccessibilityPermission { self.scheduleAutoClean() }
            }
        }
        let onLaunch = nc.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.refresh()
            }
        }
        workspaceObservers = [onTerminate, onLaunch]
    }

    private func scheduleAutoClean() {
        autoCleanTask?.cancel()
        let delay = max(0.5, autoCleanDelaySeconds)
        autoCleanTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled, let self, self.autoCleanEnabled, self.hasAccessibilityPermission else { return }
            self.refresh()
            if !self.closedRecentApps.isEmpty { self.cleanAllClosedApps(silentIfEmpty: true) }
        }
    }

    func refresh() {
        hasAccessibilityPermission = DockAccessibilityRemover.isTrusted()
        CFPreferencesAppSynchronize(Keys.dockDomain)
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
        showRecentsEnabled = (CFPreferencesCopyAppValue(Keys.showRecents, Keys.dockDomain) as? NSNumber)?.boolValue ?? true

        let running = currentRunningMatchers()
        if hasAccessibilityPermission, let liveApps = DockAccessibilityRemover.fetchLiveRecentApps() {
            recentApps = liveApps.map { app in
                let alive = app.isRunning || isRunning(bundleId: app.bundleIdentifier, path: app.appPath, in: running)
                return DockRecentApp(id: app.id, name: app.name, bundleIdentifier: app.bundleIdentifier, appPath: app.appPath, isRunning: alive)
            }
            return
        }

        let raw = (CFPreferencesCopyAppValue(Keys.recentApps, Keys.dockDomain) as? [[String: Any]]) ?? []
        recentApps = raw.enumerated().map { idx, entry in
            let tile = entry["tile-data"] as? [String: Any]
            let name = (tile?["file-label"] as? String) ?? "Unknown App"
            let bid = tile?["bundle-identifier"] as? String
            let path = (tile?["file-data"] as? [String: Any])
                .flatMap { $0["_CFURLString"] as? String }
                .flatMap(URL.init(string:))?.standardizedFileURL.path
            let id = (entry["GUID"] as? NSNumber).map { "guid-\($0.int64Value)" } ?? bid.map { "bid-\($0)-\(idx)" } ?? "idx-\(idx)-\(name)"
            return DockRecentApp(id: id, name: name, bundleIdentifier: bid, appPath: path, isRunning: isRunning(bundleId: bid, path: path, in: running))
        }
    }

    private func currentRunningMatchers() -> (bids: Set<String>, paths: Set<String>) {
        var bids = Set<String>(), paths = Set<String>()
        for app in NSWorkspace.shared.runningApplications where !app.isTerminated {
            if let bid = app.bundleIdentifier?.lowercased() { bids.insert(bid) }
            if let p = app.bundleURL?.standardizedFileURL.path { paths.insert(PathNormalizer.normalize(p)) }
        }
        return (bids, paths)
    }

    private func isRunning(bundleId: String?, path: String?, in set: (bids: Set<String>, paths: Set<String>)) -> Bool {
        if let bid = bundleId?.lowercased(), set.bids.contains(bid) { return true }
        if let p = path.map(PathNormalizer.normalize), set.paths.contains(p) { return true }
        return false
    }

    // MARK: - Cleaning Actions

    func cleanAllClosedApps(silentIfEmpty: Bool = false) {
        checkAccessibilityPermission()
        guard hasAccessibilityPermission else { showStatusMessage(l10n.msgNeedAuth); requestAccessibilityPermission(); return }
        guard !isCleaning else { return }
        refresh()
        let targets = closedRecentApps
        guard !targets.isEmpty else {
            if !silentIfEmpty { showStatusMessage(l10n.msgCleanEmpty) }
            return
        }
        runRemoval(targets) { [weak self] count in
            guard let self else { return }
            self.showStatusMessage(count > 0 ? self.l10n.removedCount(count) : self.l10n.msgCleanFailed)
        }
    }

    func removeSingleApp(_ target: DockRecentApp) {
        checkAccessibilityPermission()
        guard hasAccessibilityPermission else { showStatusMessage(l10n.msgNeedAuth); requestAccessibilityPermission(); return }
        guard !isCleaning else { return }
        runRemoval([target]) { [weak self] count in
            guard let self else { return }
            self.showStatusMessage(count > 0 ? self.l10n.removedOne(target.name) : self.l10n.removeFailed(target.name))
        }
    }

    private func runRemoval(_ targets: [DockRecentApp], completion: @escaping @MainActor (Int) -> Void) {
        isCleaning = true
        Task.detached(priority: .userInitiated) {
            let count = DockAccessibilityRemover.removeRecentApps(targets)
            try? await Task.sleep(nanoseconds: 180_000_000)
            await MainActor.run {
                self.isCleaning = false
                self.refresh()
                completion(count)
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            await MainActor.run { self.refresh() }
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
