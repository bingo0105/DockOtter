import AppKit
import ApplicationServices
import Foundation

/// 通过 macOS 辅助功能（AXUIElement）直接触发 Dock 原生「从程序坞中移除」，
/// 实现零重启、零抖动的平滑移除动画。
enum DockAccessibilityRemover {
    /// 检查当前进程是否已获得辅助功能权限
    static func isTrusted(prompt: Bool = false) -> Bool {
        if prompt {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    /// 打开系统设置 → 隐私与安全性 → 辅助功能
    static func openAccessibilitySettings() {
        _ = isTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 读取 Dock 左侧常驻固定应用（persistent-apps）的匹配集合，防止自定义空白分隔块导致误判
    private static func persistentAppMatchers() -> (bundleIds: Set<String>, paths: Set<String>) {
        var bundleIds = Set<String>()
        var paths = Set<String>()
        let dockDomain = "com.apple.dock" as CFString
        guard let raw = CFPreferencesCopyAppValue("persistent-apps" as CFString, dockDomain) as? [[String: Any]] else {
            return (bundleIds, paths)
        }
        for entry in raw {
            guard let tileData = entry["tile-data"] as? [String: Any] else { continue }
            if let bid = tileData["bundle-identifier"] as? String {
                bundleIds.insert(bid.lowercased())
            }
            if let fileData = tileData["file-data"] as? [String: Any],
               let urlStr = fileData["_CFURLString"] as? String,
               let url = URL(string: urlStr) {
                paths.insert(normalizePath(url.standardizedFileURL.path))
            }
        }
        return (bundleIds, paths)
    }

    private static func isPersistentApp(bundleId: String?, appPath: String?, matchers: (bundleIds: Set<String>, paths: Set<String>)) -> Bool {
        if let bid = bundleId?.lowercased(), matchers.bundleIds.contains(bid) {
            return true
        }
        if let path = appPath.map(normalizePath), matchers.paths.contains(path) {
            return true
        }
        return false
    }

    /// 从 Dock 实时 AX 树读取分隔线右侧当前实际显示的未固定应用（零缓存延迟，所见即所得）
    static func fetchLiveRecentApps() -> [DockRecentApp]? {
        guard isTrusted(),
              let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        guard let dockList = findDockList(in: dockElement) else {
            return nil
        }

        let persistent = persistentAppMatchers()
        let items = children(of: dockList)
        var passedSeparator = false
        var results: [DockRecentApp] = []

        for (index, item) in items.enumerated() {
            let subrole = stringAttribute(item, kAXSubroleAttribute) ?? ""
            if subrole == "AXSeparatorDockItem" {
                passedSeparator = true
                continue
            }

            guard passedSeparator, subrole == "AXApplicationDockItem" else { continue }

            let title = stringAttribute(item, kAXTitleAttribute) ?? "Unknown App"
            let url = urlAttribute(item, kAXURLAttribute)
            let appPath = url?.standardizedFileURL.path
            let bundleId = url.flatMap { Bundle(url: $0)?.bundleIdentifier }

            // 硬排除左侧常驻固定应用（即使 Dock 中添加了自定义空白分隔块也绝不误判）
            if isPersistentApp(bundleId: bundleId, appPath: appPath, matchers: persistent) {
                continue
            }

            let axIsRunning = boolAttribute(item, "AXIsApplicationRunning") ?? false

            let id: String
            if let bundleId {
                id = "ax-bid-\(bundleId.lowercased())"
            } else if let appPath {
                id = "ax-path-\(normalizePath(appPath))"
            } else {
                id = "ax-idx-\(index)-\(title)"
            }

            results.append(
                DockRecentApp(
                    id: id,
                    guid: nil,
                    name: title,
                    bundleIdentifier: bundleId,
                    appPath: appPath,
                    isRunning: axIsRunning
                )
            )
        }

        return results
    }

    /// 逐个平滑移除指定的已关闭最近 App（仅操作分隔线右侧的未运行最近应用，绝不误删左侧固定 App）
    static func removeRecentApps(_ targets: [DockRecentApp]) -> Int {
        guard isTrusted(), !targets.isEmpty else { return 0 }

        var removedCount = 0
        for target in targets {
            if removeSingleRecentApp(target) {
                removedCount += 1
                // 给 Dock 原生收起动画留出短暂间隔，避免 AX 树竞争
                Thread.sleep(forTimeInterval: 0.12)
            }
        }
        return removedCount
    }

    private static func removeSingleRecentApp(_ target: DockRecentApp) -> Bool {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return false
        }

        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        guard let dockList = findDockList(in: dockElement) else {
            return false
        }

        guard let targetItem = findRecentClosedDockItem(matching: target, in: dockList) else {
            return false
        }

        // 1. 打开该 Dock 图标的原生右键菜单
        let showMenuStatus = AXUIElementPerformAction(targetItem, kAXShowMenuAction as CFString)
        guard showMenuStatus == .success else {
            return false
        }

        // 2. 高频轮询等待 AXMenu 出现（15ms 步进，极大缩短右键菜单闪现时间）
        var rootMenu: AXUIElement?
        for _ in 0..<25 {
            Thread.sleep(forTimeInterval: 0.015)
            if let menu = findChildMenu(in: targetItem) {
                rootMenu = menu
                break
            }
        }

        guard let menu = rootMenu else {
            return false
        }

        // 3. 若一级菜单中出现「退出 / 强制退出」，说明该进程仍存活，Dock 不提供移除项，立刻关闭菜单退出
        if hasQuitOrForceQuitItem(in: menu) {
            dismissMenu(menu)
            return false
        }

        // 4. 优先在一级菜单中查找「从程序坞中移除」，找不到再读取「选项 / Options」子菜单查找
        if let directRemoveItem = findRemoveMenuItem(in: menu) {
            let pressed = AXUIElementPerformAction(directRemoveItem, kAXPressAction as CFString) == .success
            if !pressed {
                dismissMenu(menu)
            }
            return pressed
        }

        if let optionsItem = findOptionsMenuItem(in: menu) {
            // macOS Dock 的子菜单通常已直接挂载在 optionsItem 的 children 中，优先直接读取，避免无效点击
            var subMenu = findChildMenu(in: optionsItem)
            if subMenu == nil {
                for _ in 0..<6 {
                    Thread.sleep(forTimeInterval: 0.015)
                    if let found = findChildMenu(in: optionsItem) {
                        subMenu = found
                        break
                    }
                }
            }

            if let subMenu, let removeItem = findRemoveMenuItem(in: subMenu) {
                let pressed = AXUIElementPerformAction(removeItem, kAXPressAction as CFString) == .success
                if !pressed {
                    dismissMenu(menu)
                }
                return pressed
            }
        }

        // 未找到移除项时彻底关闭菜单，绝不残留在屏幕上
        dismissMenu(menu)
        return false
    }

    private static func dismissMenu(_ menu: AXUIElement) {
        AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        // 补发 ESC 键确保 Dock 原生弹出菜单 100% 关闭
        if let source = CGEventSource(stateID: .hidSystemState),
           let keyDown = CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: true),
           let keyUp = CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: false) {
            keyDown.post(tap: .cghidEventTap)
            keyUp.post(tap: .cghidEventTap)
        }
    }

    private static func hasQuitOrForceQuitItem(in menu: AXUIElement) -> Bool {
        let quitKeywords = ["强制退出", "強制結束", "force quit", "退出", "結束", "quit"]
        for item in children(of: menu) {
            let title = (stringAttribute(item, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if quitKeywords.contains(where: { title == $0 || title.hasPrefix($0) }) {
                return true
            }
        }
        return false
    }

    // MARK: - AX Tree Helpers

    private static func findDockList(in dockApp: AXUIElement) -> AXUIElement? {
        for child in children(of: dockApp) {
            if stringAttribute(child, kAXRoleAttribute) == kAXListRole {
                return child
            }
        }
        return nil
    }

    /// 仅在第一个分隔线（AXSeparatorDockItem）之后查找匹配的未运行应用图标，并硬排除 persistent-apps
    private static func findRecentClosedDockItem(matching target: DockRecentApp, in dockList: AXUIElement) -> AXUIElement? {
        let persistent = persistentAppMatchers()
        let items = children(of: dockList)
        var passedSeparator = false

        let targetPath = target.appPath.map(normalizePath)
        let targetName = target.name.lowercased()

        for item in items {
            let subrole = stringAttribute(item, kAXSubroleAttribute) ?? ""
            if subrole == "AXSeparatorDockItem" {
                passedSeparator = true
                continue
            }

            // 严格跳过分隔线左侧的常驻固定 App
            guard passedSeparator else { continue }
            guard subrole == "AXApplicationDockItem" else { continue }

            // 再次确认该图标确实未在运行
            if boolAttribute(item, "AXIsApplicationRunning") == true {
                continue
            }

            let itemURL = urlAttribute(item, kAXURLAttribute)
            let itemPath = itemURL?.standardizedFileURL.path
            let itemBid = itemURL.flatMap { Bundle(url: $0)?.bundleIdentifier }

            // 硬排除左侧常驻固定应用
            if isPersistentApp(bundleId: itemBid, appPath: itemPath, matchers: persistent) {
                continue
            }

            // 优先按应用文件路径精确匹配
            if let targetPath, let itemPath {
                if normalizePath(itemPath) == targetPath {
                    return item
                }
            }

            // 兜底按标题匹配
            if let title = stringAttribute(item, kAXTitleAttribute)?.lowercased(), title == targetName {
                return item
            }
        }

        return nil
    }

    private static func findChildMenu(in element: AXUIElement) -> AXUIElement? {
        for child in children(of: element) {
            if stringAttribute(child, kAXRoleAttribute) == kAXMenuRole {
                return child
            }
        }
        return nil
    }

    private static func findOptionsMenuItem(in menu: AXUIElement) -> AXUIElement? {
        let optionKeywords = [
            "选项", "選項", "options", "オプション", "옵션",
            "optionen", "opciones", "opzioni", "opções", "параметры"
        ]
        let items = children(of: menu)

        // 先按关键词匹配
        for item in items {
            let title = (stringAttribute(item, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if optionKeywords.contains(where: { title == $0 || title.contains($0) }) {
                return item
            }
        }

        // 兜底：找带子 AXMenu 的菜单项
        for item in items {
            if findChildMenu(in: item) != nil {
                return item
            }
        }
        return nil
    }

    private static func findRemoveMenuItem(in menu: AXUIElement) -> AXUIElement? {
        let removeKeywords = [
            "从程序坞中移除",
            "從「程式塢」移除",
            "從程式塢移除",
            "remove from dock",
            "dockから削除",
            "dock에서 제거",
            "aus dem dock entfernen",
            "supprimer du dock",
            "eliminar del dock",
            "rimuovi dal dock",
            "remover do dock",
            "удалить из dock"
        ]

        for item in children(of: menu) {
            let title = (stringAttribute(item, kAXTitleAttribute) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if removeKeywords.contains(where: { title.contains($0) }) {
                return item
            }
        }
        return nil
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        guard status == .success, let list = value as? [AXUIElement] else {
            return []
        }
        return list
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success else { return nil }
        return value as? String
    }

    private static func boolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success else { return nil }
        if let boolVal = value as? Bool {
            return boolVal
        }
        if let numVal = value as? NSNumber {
            return numVal.boolValue
        }
        return nil
    }

    private static func urlAttribute(_ element: AXUIElement, _ attribute: String) -> URL? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success else { return nil }
        if let url = value as? URL {
            return url
        }
        if let str = value as? String {
            return URL(string: str)
        }
        return nil
    }

    private static func normalizePath(_ path: String) -> String {
        var normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized.lowercased()
    }
}
