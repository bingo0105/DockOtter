import Foundation

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system, zhHans, en
    public var id: String { rawValue }

    public var resolvedIsChinese: Bool {
        switch self {
        case .zhHans: return true
        case .en: return false
        case .system: return (Locale.preferredLanguages.first?.lowercased() ?? "en").hasPrefix("zh")
        }
    }
}

public struct L10n: Sendable {
    public let isChinese: Bool
    public init(language: AppLanguage) { self.isChinese = language.resolvedIsChinese }
    public func t(_ zh: String, _ en: String) -> String { isChinese ? zh : en }

    // Sidebar
    public var sidebarGroupDock: String { t("应用", "Apps") }
    public var sidebarGroupApp: String { t("其他", "Other") }
    public var toggleSidebarHelp: String { t("折叠 / 展开侧边栏", "Toggle Sidebar") }
    public var tabOverview: String { t("程序坞清理", "Dock Cleaner") }
    public var tabAutomation: String { t("自动化与快捷键", "Automation") }
    public var tabWhitelist: String { t("白名单", "Whitelist") }
    public var tabGeneral: String { t("通用与权限", "General") }
    public var tabAbout: String { t("关于", "About") }

    // Status & Actions
    public var statusReady: String { t("零抖动模式就绪", "Zero-Flicker Ready") }
    public var statusNeedAuth: String { t("待开启辅助功能", "Accessibility Needed") }
    public var dockClean: String { t("程序坞很干净", "Your Dock is clean") }
    public var cleanBadge: String { t("已干净", "Clean") }
    public var cleanNow: String { t("一键清理", "Clean Now") }
    public var remove: String { t("移除", "Remove") }
    public var ignore: String { t("忽略", "Ignore") }
    public var add: String { t("加入", "Add") }
    public var refreshHelp: String { t("刷新列表", "Refresh") }
    public var openMainWindow: String { t("打开主窗口", "Open Window") }
    public var quit: String { t("退出", "Quit") }
    public var quitApp: String { t("退出 DockOtter", "Quit DockOtter") }
    public var running: String { t("运行中", "Running") }
    public var goAuthorize: String { t("前往授权", "Grant Access") }
    public var openSystemSettings: String { t("前往系统设置开启", "Open System Settings") }
    public var authorized: String { t("已授权", "Authorized") }
    public var enabled: String { t("已开启", "Enabled") }
    public var disabled: String { t("已关闭", "Disabled") }

    // Dynamic strings
    public func foundClosed(_ n: Int) -> String { t("发现 \(n) 个已关闭的滞留应用", "\(n) quit app\(n == 1 ? "" : "s") lingering in Dock") }
    public func cleanButton(_ n: Int) -> String { t("一键清理已关闭应用 (\(n))", "Clean Quit Apps (\(n))") }
    public func keepSummary(running: Int, ignored: Int) -> String {
        ignored > 0
            ? t("保留 \(running) 个运行中 · 已忽略 \(ignored) 个白名单应用", "Keeping \(running) running · \(ignored) whitelisted")
            : t("保留 \(running) 个运行中的最近应用，不会误删左侧固定应用", "Keeping \(running) running recent apps; pinned apps are untouched")
    }
    public func removedCount(_ n: Int) -> String { t("已无痕移除 \(n) 个已关闭的应用", "Smoothly removed \(n) quit app\(n == 1 ? "" : "s")") }
    public func removedOne(_ name: String) -> String { t("已无痕移除「\(name)」", "Removed \"\(name)\" from Dock") }
    public func removeFailed(_ name: String) -> String { t("未能移除「\(name)」，请刷新重试", "Could not remove \"\(name)\". Please refresh and retry.") }
    public func whitelisted(_ name: String) -> String { t("已将「\(name)」加入白名单", "Added \"\(name)\" to whitelist") }
    public func unwhitelisted(_ name: String) -> String { t("已将「\(name)」移出白名单", "Removed \"\(name)\" from whitelist") }
    public func trashSummary(count: Int, size: String?) -> String {
        if let size, !size.isEmpty { return t("\(count) 个项目 · 约 \(size)", "\(count) item\(count == 1 ? "" : "s") · \(size)") }
        return t("\(count) 个项目", "\(count) item\(count == 1 ? "" : "s")")
    }

    // Sections
    public var secClosedApps: String { t("已关闭的滞留应用", "Quit Apps Lingering in Dock") }
    public var secRunningApps: String { t("正在运行的最近应用（自动保留）", "Running Recent Apps (Kept)") }
    public var secTrash: String { t("废纸篓", "Trash") }
    public var emptyTrash: String { t("清空废纸篓", "Empty Trash") }
    public var trashIsEmpty: String { t("废纸篓是空的", "Trash is empty") }
    public var trashReady: String { t("一键清空系统废纸篓", "Empty macOS Trash with one click") }
    public var emptyClosedApps: String { t("当前没有已彻底退出但仍停留在程序坞的应用", "No quit apps are lingering in your Dock right now.") }
    public var warnAccessibility: String { t("尚未开启「辅助功能」权限，点击清理前需先授权", "Accessibility permission is required before cleaning.") }
    public var secAutoClean: String { t("自动清理", "Auto-Clean") }
    public var autoCleanTitle: String { t("应用退出后自动清理", "Auto-clean when apps quit") }
    public var autoCleanSub: String { t("监听应用彻底退出（⌘Q）事件，自动平滑移除滞留图标，不重启程序坞", "Automatically removes quit apps smoothly without restarting the Dock.") }
    public var debounceDelay: String { t("防抖延迟时间", "Debounce delay") }
    public var secHotkey: String { t("快捷操作", "Shortcuts & Gestures") }
    public var hotkeyLabel: String { t("全局快捷键一键清理", "Global shortcut to clean") }
    public var doubleClickTitle: String { t("双击图标直接清理", "Double-click icon to clean") }
    public var doubleClickSub: String { t("双击顶部菜单栏小水獭图标直接清理，单击打开弹窗", "Double-click the menu bar otter to clean; single-click to open popover.") }
    public var secWhitelist: String { t("已加入白名单", "Whitelisted Apps") }
    public var secAllApps: String { t("全部已安装应用", "All Installed Apps") }
    public var whitelistHint: String { t("白名单中的应用即使彻底退出，也会保留在程序坞最近使用区，不会被一键清理或自动清理移除。", "Whitelisted apps stay in the Dock's recent section even after quitting and are skipped during cleaning.") }
    public var whitelistEmpty: String { t("暂无白名单应用，可从下方应用列表中点击「加入」添加。", "No whitelisted apps yet. Click \"Add\" on any app below.") }
    public var searchPlaceholder: String { t("搜索应用名称或 Bundle ID…", "Search apps by name or bundle ID…") }
    public var loadingApps: String { t("正在扫描已安装应用…", "Scanning installed apps…") }
    public var noMatch: String { t("未找到匹配的应用", "No matching apps found") }
    public var pickOtherApp: String { t("从其他位置选择应用…", "Choose App from Elsewhere…") }
    public var secStartup: String { t("启动与显示", "Startup & Appearance") }
    public var launchAtLoginTitle: String { t("开机自启动", "Launch at Login") }
    public var launchAtLoginSub: String { t("登录 macOS 时自动在顶部菜单栏启动 DockOtter", "Automatically start DockOtter in the menu bar when you log in.") }
    public var showWindowOnLaunchTitle: String { t("手动打开时显示主窗口", "Show main window on launch") }
    public var showWindowOnLaunchSub: String { t("关闭后启动将直接静默驻留顶部菜单栏（开机自启默认静默）", "When off, launches quietly into the menu bar (Login items always start silently).") }
    public var smartDockIconTitle: String { t("打开主窗口时在程序坞显示图标", "Show Dock icon when window is open") }
    public var smartDockIconSub: String { t("主窗口打开时显示水獭图标，关闭主窗口后自动隐藏回顶部菜单栏", "Shows the Dock icon while the main window is open and hides it when closed.") }
    public var languageTitle: String { t("界面语言", "Language") }
    public var languageSystem: String { t("跟随系统", "System Default") }
    public var secPermissions: String { t("系统权限与状态", "Permissions & Dock Status") }
    public var accessibilityTitle: String { t("辅助功能权限", "Accessibility Permission") }
    public var accessibilitySub: String { t("用于零抖动触发原生「从程序坞中移除」动作", "Required for zero-flicker native removal from the Dock.") }
    public var showRecentsTitle: String { t("系统「显示最近使用的 App」", "macOS \"Show recent apps in Dock\"") }
    public var aboutDesc: String { t("水獭天生爱整洁。DockOtter 让你安心开启 macOS「显示最近使用的 App」，并在应用彻底退出后帮你无痕清理滞留图标。", "Otters love keeping things spotless. DockOtter lets you keep macOS \"Show recent apps in Dock\" enabled while smoothly sweeping away quit apps.") }
    public var checkUpdates: String { t("检查更新", "Check for Updates") }
    public var checkingUpdates: String { t("正在检查…", "Checking…") }
    public var upToDate: String { t("当前已是最新版本", "You're up to date") }
    public var installAndRelaunch: String { t("立即更新并重启", "Install & Relaunch") }
    public var downloadManually: String { t("手动下载", "Manual Download") }
    public var installingUpdate: String { t("正在安装并准备重启…", "Installing update…") }
    public func downloading(_ pct: Int) -> String { t("正在下载更新 \(pct)%", "Downloading update \(pct)%") }
    public func newVersion(_ v: String) -> String { t("发现新版本 v\(v)", "New version v\(v) available") }
    public var msgCleanEmpty: String { t("程序坞很干净，没有滞留的已关闭应用", "Dock is already clean.") }
    public var msgNeedAuth: String { t("请先在系统设置 → 辅助功能中勾选 DockOtter", "Please enable DockOtter in System Settings → Accessibility.") }
    public var msgCleanFailed: String { t("未能移除滞留应用，请确认辅助功能权限正常", "Could not remove apps. Please verify Accessibility permission.") }
    public var msgLoginOn: String { t("已开启开机自启动", "Launch at Login enabled") }
    public var msgLoginOff: String { t("已关闭开机自启动", "Launch at Login disabled") }
    public var msgLoginFailed: String { t("开机自启设置失败：请先将 DockOtter 拖入「应用程序」", "Move DockOtter to Applications to enable Launch at Login.") }
}
