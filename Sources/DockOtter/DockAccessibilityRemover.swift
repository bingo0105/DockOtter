import AppKit
import ApplicationServices
import DockOtterCore
import Foundation

/// 通过 macOS 辅助功能（AXUIElement）实现零抖动读取与移除 Dock 最近应用
enum DockAccessibilityRemover {
    private static let optionKeywords = ["选项", "選項", "options", "オプション", "옵션", "optionen", "opciones", "opzioni", "opções", "параметры"]
    private static let removeKeywords = ["从程序坞中移除", "從「程式塢」移除", "從程式塢移除", "remove from dock", "dockから削除", "dock에서 제거", "aus dem dock entfernen", "supprimer du dock", "eliminar del dock", "rimuovi dal dock", "remover do dock", "удалить из dock"]
    private static let quitKeywords = ["强制退出", "強制結束", "force quit", "退出", "結束", "quit"]

    static func isTrusted(prompt: Bool = false) -> Bool {
        guard prompt else { return AXIsProcessTrusted() }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    static func openAccessibilitySettings() {
        _ = isTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// 读取 Dock 实时 AX 树中分隔线右侧的未固定应用（单次批量 IPC + 硬排除 persistent-apps）
    static func fetchLiveRecentApps() -> [DockRecentApp]? {
        guard isTrusted(), let items = enumerateRightSideApps() else { return nil }
        return items.enumerated().map { idx, info in
            let id = info.bundleId.map { "ax-bid-\($0.lowercased())" }
                ?? info.path.map { "ax-path-\(PathNormalizer.normalize($0))" }
                ?? "ax-idx-\(idx)-\(info.title)"
            return DockRecentApp(id: id, name: info.title, bundleIdentifier: info.bundleId, appPath: info.path, isRunning: info.isRunning)
        }
    }

    /// 逐个平滑移除指定的已关闭最近应用
    static func removeRecentApps(_ targets: [DockRecentApp]) -> Int {
        guard isTrusted(), !targets.isEmpty else { return 0 }
        var removed = 0
        for target in targets where removeSingle(target) {
            removed += 1
            Thread.sleep(forTimeInterval: 0.12)
        }
        return removed
    }

    // MARK: - Core AX Removal

    private static func removeSingle(_ target: DockRecentApp) -> Bool {
        guard let candidates = enumerateRightSideApps() else { return false }
        let targetPath = target.appPath.map(PathNormalizer.normalize)
        let targetName = target.name.lowercased()

        guard let match = candidates.first(where: { item in
            guard !item.isRunning else { return false }
            if let tp = targetPath, let ip = item.path, PathNormalizer.normalize(ip) == tp { return true }
            return item.title.lowercased() == targetName
        }) else {
            return false
        }

        // 1. 弹出 Dock 图标右键菜单
        guard AXUIElementPerformAction(match.element, kAXShowMenuAction as CFString) == .success,
              let menu = waitForChildMenu(in: match.element, attempts: 25) else {
            return false
        }

        // 2. 安全防线：若一级菜单含「退出 / 强制退出」，说明进程仍存活，立即关闭菜单退出
        if menuHasKeyword(menu, keywords: quitKeywords, exactOrPrefix: true) {
            dismissMenu(menu)
            return false
        }

        // 3. 优先在一级菜单中找「从程序坞中移除」
        if let direct = findMenuItem(in: menu, matching: removeKeywords) {
            return pressOrDismiss(direct, rootMenu: menu)
        }

        // 4. 展开「选项 / Options」子菜单（macOS Dock 子菜单为懒加载，需在确认无退出项后触发 AXPress 展开）
        if let optionsItem = findOptionsMenuItem(in: menu) {
            var subMenu = findChildMenu(in: optionsItem)
            if subMenu == nil {
                _ = AXUIElementPerformAction(optionsItem, kAXPressAction as CFString)
                subMenu = waitForChildMenu(in: optionsItem, attempts: 15)
            }
            if let subMenu, let removeItem = findMenuItem(in: subMenu, matching: removeKeywords) {
                return pressOrDismiss(removeItem, rootMenu: menu)
            }
        }

        dismissMenu(menu)
        return false
    }

    // MARK: - Shared AX Tree Enumeration (Batched IPC + Persistent Hard-Exclusion)

    private struct AXDockAppInfo {
        let element: AXUIElement
        let title: String
        let path: String?
        let bundleId: String?
        let isRunning: Bool
    }

    private static func enumerateRightSideApps() -> [AXDockAppInfo]? {
        guard let dockApp = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            return nil
        }
        let dockElement = AXUIElementCreateApplication(dockApp.processIdentifier)
        AXUIElementSetMessagingTimeout(dockElement, 1.0) // 防止 Dock 卡顿时线程阻塞 6 秒

        guard let dockList = children(of: dockElement).first(where: { axValue($0, kAXRoleAttribute) as String? == kAXListRole }) else {
            return nil
        }

        let persistent = persistentAppMatchers()
        let batchAttrs = [kAXSubroleAttribute, kAXTitleAttribute, kAXURLAttribute, "AXIsApplicationRunning"] as CFArray
        var passedSeparator = false
        var results: [AXDockAppInfo] = []

        for item in children(of: dockList) {
            var valuesRef: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(item, batchAttrs, [], &valuesRef) == .success,
                  let vals = valuesRef as? [Any], vals.count == 4 else { continue }

            let subrole = (vals[0] as? String) ?? ""
            if subrole == "AXSeparatorDockItem" {
                passedSeparator = true
                continue
            }
            guard passedSeparator, subrole == "AXApplicationDockItem" else { continue }

            let title = (vals[1] as? String) ?? "Unknown App"
            let url = (vals[2] as? URL) ?? (vals[2] as? String).flatMap(URL.init(string:))
            let path = url?.standardizedFileURL.path
            let bid = url.flatMap { AppMetadataCache.bundleIdentifier(forAppURL: $0) }
            let isRunning = (vals[3] as? Bool) ?? (vals[3] as? NSNumber)?.boolValue ?? false

            if let b = bid?.lowercased(), persistent.bundleIds.contains(b) { continue }
            if let p = path.map(PathNormalizer.normalize), persistent.paths.contains(p) { continue }

            results.append(AXDockAppInfo(element: item, title: title, path: path, bundleId: bid, isRunning: isRunning))
        }
        return results
    }

    private static func persistentAppMatchers() -> (bundleIds: Set<String>, paths: Set<String>) {
        var bids = Set<String>(), paths = Set<String>()
        guard let raw = CFPreferencesCopyAppValue("persistent-apps" as CFString, "com.apple.dock" as CFString) as? [[String: Any]] else {
            return (bids, paths)
        }
        for entry in raw {
            guard let tile = entry["tile-data"] as? [String: Any] else { continue }
            if let bid = tile["bundle-identifier"] as? String { bids.insert(bid.lowercased()) }
            if let fd = tile["file-data"] as? [String: Any],
               let s = fd["_CFURLString"] as? String,
               let url = URL(string: s) {
                paths.insert(PathNormalizer.normalize(url.standardizedFileURL.path))
            }
        }
        return (bids, paths)
    }

    // MARK: - Minimal AX Helpers

    private static func pressOrDismiss(_ item: AXUIElement, rootMenu: AXUIElement) -> Bool {
        let ok = AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
        if !ok { dismissMenu(rootMenu) }
        return ok
    }

    private static func dismissMenu(_ menu: AXUIElement) {
        AXUIElementPerformAction(menu, kAXCancelAction as CFString)
        if let src = CGEventSource(stateID: .hidSystemState),
           let down = CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: 53, keyDown: false) {
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private static func waitForChildMenu(in element: AXUIElement, attempts: Int) -> AXUIElement? {
        for _ in 0..<attempts {
            Thread.sleep(forTimeInterval: 0.015)
            if let menu = findChildMenu(in: element) { return menu }
        }
        return nil
    }

    private static func findChildMenu(in element: AXUIElement) -> AXUIElement? {
        children(of: element).first { axValue($0, kAXRoleAttribute) as String? == kAXMenuRole }
    }

    private static func findOptionsMenuItem(in menu: AXUIElement) -> AXUIElement? {
        let items = children(of: menu)
        return items.first { item in
            let title = normalizedTitle(item)
            return optionKeywords.contains { title == $0 || title.contains($0) }
        } ?? items.first { findChildMenu(in: $0) != nil }
    }

    private static func findMenuItem(in menu: AXUIElement, matching keywords: [String]) -> AXUIElement? {
        children(of: menu).first { item in
            let title = normalizedTitle(item)
            return keywords.contains { title.contains($0) }
        }
    }

    private static func menuHasKeyword(_ menu: AXUIElement, keywords: [String], exactOrPrefix: Bool) -> Bool {
        children(of: menu).contains { item in
            let title = normalizedTitle(item)
            return keywords.contains { exactOrPrefix ? (title == $0 || title.hasPrefix($0)) : title.contains($0) }
        }
    }

    private static func normalizedTitle(_ element: AXUIElement) -> String {
        (axValue(element, kAXTitleAttribute) as String? ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        axValue(element, kAXChildrenAttribute) ?? []
    }

    private static func axValue<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? T
    }
}
