import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case zhHans
    case en

    var id: String { rawValue }

    var resolvedIsChinese: Bool {
        switch self {
        case .zhHans:
            return true
        case .en:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("zh")
        }
    }
}

struct L10n {
    let isChinese: Bool

    init(language: AppLanguage) {
        self.isChinese = language.resolvedIsChinese
    }

    func t(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }

    // MARK: - Tabs
    var sidebarGroupDock: String { t("应用", "Apps") }
    var sidebarGroupApp: String { t("其他", "Other") }
    var toggleSidebarHelp: String { t("折叠 / 展开侧边栏", "Toggle Sidebar") }
    var tabOverview: String { t("程序坞清理", "Dock Cleaner") }
    var tabAutomation: String { t("自动化与快捷键", "Automation") }
    var tabWhitelist: String { t("白名单", "Whitelist") }
    var tabGeneral: String { t("通用与权限", "General") }
    var tabAbout: String { t("关于", "About") }

    // MARK: - Status
    var statusZeroFlickerReady: String { t("零抖动模式就绪", "Zero-Flicker Ready") }
    var statusNeedAccessibility: String { t("待开启辅助功能", "Accessibility Needed") }
    var dockIsClean: String { t("程序坞很干净", "Your Dock is clean") }
    var dockNoNeedClean: String { t("程序坞无需清理", "Dock is Already Clean") }

    func foundClosedApps(_ count: Int) -> String {
        t("发现 \(count) 个已关闭的滞留应用", "\(count) quit app\(count == 1 ? "" : "s") lingering in Dock")
    }

    func keepRunningAndIgnored(running: Int, ignored: Int) -> String {
        if ignored > 0 {
            return t("保留 \(running) 个运行中 · 已忽略 \(ignored) 个白名单应用", "Keeping \(running) running · \(ignored) whitelisted")
        }
        return t("保留 \(running) 个运行中的最近应用，不会误删左侧固定应用", "Keeping \(running) running recent apps; pinned apps are untouched")
    }

    func cleanAllButton(_ count: Int) -> String {
        t("一键清理已关闭应用 (\(count))", "Clean Quit Apps (\(count))")
    }

    func removedCountMessage(_ count: Int) -> String {
        t("已无痕移除 \(count) 个已关闭的应用", "Smoothly removed \(count) quit app\(count == 1 ? "" : "s")")
    }

    func removedSingleMessage(_ name: String) -> String {
        t("已无痕移除「\(name)」", "Removed \"\(name)\" from Dock")
    }

    func removeFailedSingle(_ name: String) -> String {
        t("未能移除「\(name)」，请刷新重试", "Could not remove \"\(name)\". Please refresh and retry.")
    }

    func addedToWhitelist(_ name: String) -> String {
        t("已将「\(name)」加入白名单", "Added \"\(name)\" to whitelist")
    }

    func removedFromWhitelist(_ name: String) -> String {
        t("已将「\(name)」移出白名单", "Removed \"\(name)\" from whitelist")
    }

    func keepRunningBadge(_ count: Int) -> String {
        t("保留 \(count) 个运行中", "\(count) running kept")
    }

    // MARK: - Actions & Labels
    var cleanNow: String { t("一键清理", "Clean Now") }
    var remove: String { t("移除", "Remove") }
    var ignore: String { t("忽略", "Ignore") }
    var refreshHelp: String { t("刷新程序坞列表", "Refresh Dock recents") }
    var openMainWindow: String { t("打开主窗口", "Open Window") }
    var quit: String { t("退出", "Quit") }
    var quitApp: String { t("退出 DockOtter", "Quit DockOtter") }
    var exited: String { t("已退出", "Quit") }
    var running: String { t("运行中", "Running") }
    var goAuthorize: String { t("前往授权", "Grant Access") }
    var openSystemSettings: String { t("前往系统设置开启", "Open System Settings") }
    var authorized: String { t("已授权", "Authorized") }
    var enabled: String { t("已开启", "Enabled") }
    var disabled: String { t("已关闭", "Disabled") }
    var addApp: String { t("添加应用…", "Add App…") }

    // MARK: - Trash
    var secTrash: String { t("废纸篓", "Trash") }
    var emptyTrash: String { t("清空废纸篓", "Empty Trash") }
    var trashIsEmpty: String { t("废纸篓是空的", "Trash is empty") }
    var trashReady: String { t("一键清空系统废纸篓", "Empty macOS Trash with one click") }
    func trashItemsSummary(count: Int, size: String?) -> String {
        if let size, !size.isEmpty {
            return t("\(count) 个项目 · 约 \(size)", "\(count) item\(count == 1 ? "" : "s") · \(size)")
        }
        return t("\(count) 个项目", "\(count) item\(count == 1 ? "" : "s")")
    }

    // MARK: - Sections & Descriptions
    var secClosedApps: String { t("已关闭的滞留应用", "Quit Apps Lingering in Dock") }
    var secRunningApps: String { t("正在运行的最近应用（自动保留）", "Running Recent Apps (Kept)") }
    var emptyClosedApps: String { t("当前没有已彻底退出但仍停留在程序坞的应用", "No quit apps are lingering in your Dock right now.") }
    var warnAccessibility: String { t("尚未开启「辅助功能」权限，点击清理前需先授权", "Accessibility permission is required before cleaning.") }
    var warnShowRecentsOff: String { t("系统已关闭「显示最近使用的 App」", "\"Show recent apps in Dock\" is turned off in System Settings") }

    var secAutoClean: String { t("自动清理", "Auto-Clean") }
    var autoCleanTitle: String { t("应用退出后自动清理", "Auto-clean when apps quit") }
    var autoCleanSub: String { t("监听应用彻底退出（⌘Q）事件，自动平滑移除滞留图标，不重启程序坞", "Automatically removes quit apps smoothly without restarting the Dock.") }
    var autoCleanSubShort: String { t("平滑移除滞留项，不重启程序坞", "Smooth removal, zero Dock flicker") }
    var debounceDelay: String { t("防抖延迟时间", "Debounce delay") }
    var debounceShort: String { t("防抖延迟", "Delay") }
    var secHotkey: String { t("快捷操作", "Shortcuts & Gestures") }
    var hotkeyLabel: String { t("全局快捷键一键清理", "Global shortcut to clean") }
    var doubleClickMenuIconLabel: String { t("双击图标直接清理", "Double-click icon to clean") }
    var doubleClickMenuIconSub: String { t("双击顶部菜单栏小水獭图标直接清理，单击打开弹窗", "Double-click the menu bar otter to clean; single-click to open popover.") }

    var secWhitelist: String { t("已加入白名单", "Whitelisted Apps") }
    var secAllInstalledApps: String { t("全部已安装应用", "All Installed Apps") }
    var whitelistHint: String { t("白名单中的应用即使彻底退出，也会保留在程序坞最近使用区，不会被一键清理或自动清理移除。", "Whitelisted apps stay in the Dock's recent section even after quitting and are skipped during cleaning.") }
    var whitelistEmpty: String { t("暂无白名单应用，可从下方应用列表中点击「加入」添加。", "No whitelisted apps yet. Click \"Add\" on any app below.") }
    var searchAppsPlaceholder: String { t("搜索应用名称或 Bundle ID…", "Search apps by name or bundle ID…") }
    var addToWhitelistAction: String { t("加入", "Add") }
    var loadingApps: String { t("正在扫描已安装应用…", "Scanning installed apps…") }
    var noMatchingApps: String { t("未找到匹配的应用", "No matching apps found") }
    var pickOtherApp: String { t("从其他位置选择应用…", "Choose App from Elsewhere…") }

    var secStartup: String { t("启动与显示", "Startup & Appearance") }
    var launchAtLoginTitle: String { t("开机自启动", "Launch at Login") }
    var launchAtLoginSub: String { t("登录 macOS 时自动在顶部菜单栏启动 DockOtter", "Automatically start DockOtter in the menu bar when you log in.") }
    var showWindowOnLaunchTitle: String { t("手动打开时显示主窗口", "Show main window on launch") }
    var showWindowOnLaunchSub: String { t("关闭后启动将直接静默驻留顶部菜单栏（开机自启默认静默）", "When off, launches quietly into the menu bar (Login items always start silently).") }
    var smartDockIconTitle: String { t("打开主窗口时在程序坞显示图标", "Show Dock icon when window is open") }
    var smartDockIconSub: String { t("主窗口打开时显示水獭图标，关闭主窗口后自动隐藏回顶部菜单栏", "Shows the Dock icon while the main window is open and hides it when closed.") }
    var languageTitle: String { t("界面语言", "Language") }
    var languageSystem: String { t("跟随系统", "System Default") }

    var secPermissions: String { t("系统权限与状态", "Permissions & Dock Status") }
    var accessibilityTitle: String { t("辅助功能权限", "Accessibility Permission") }
    var accessibilitySub: String { t("用于零抖动触发原生「从程序坞中移除」动作", "Required for zero-flicker native removal from the Dock.") }
    var showRecentsTitle: String { t("系统「显示最近使用的 App」", "macOS \"Show recent apps in Dock\"") }

    var aboutDesc: String {
        t(
            "水獭天生爱整洁。DockOtter 让你安心开启 macOS「显示最近使用的 App」，并在应用彻底退出后帮你无痕清理滞留图标。",
            "Otters love keeping things spotless. DockOtter lets you keep macOS \"Show recent apps in Dock\" enabled while smoothly sweeping away quit apps."
        )
    }
    var checkUpdates: String { t("检查更新", "Check for Updates") }
    var checkingUpdates: String { t("正在检查…", "Checking…") }
    var upToDate: String { t("当前已是最新版本", "You're up to date") }
    var installAndRelaunch: String { t("立即更新并重启", "Install & Relaunch") }
    var downloadManually: String { t("手动下载", "Manual Download") }
    var installingUpdate: String { t("正在安装并准备重启…", "Installing update…") }
    func downloadingUpdate(_ pct: Int) -> String { t("正在下载更新 \(pct)%", "Downloading update \(pct)%") }
    func newVersionFound(_ v: String) -> String { t("发现新版本 v\(v)", "New version v\(v) available") }

    var msgCleanEmpty: String { t("程序坞很干净，没有滞留的已关闭应用", "Dock is already clean.") }
    var msgNeedAccessibility: String { t("请先在系统设置 → 辅助功能中勾选 DockOtter", "Please enable DockOtter in System Settings → Accessibility.") }
    var msgCleanFailed: String { t("未能移除滞留应用，请确认辅助功能权限正常", "Could not remove apps. Please verify Accessibility permission.") }
    var msgLoginOn: String { t("已开启开机自启动", "Launch at Login enabled") }
    var msgLoginOff: String { t("已关闭开机自启动", "Launch at Login disabled") }
    var msgLoginFailed: String { t("开机自启设置失败：请先将 DockOtter 拖入「应用程序」", "Move DockOtter to Applications to enable Launch at Login.") }
}
