import AppKit
import Combine
import CoreGraphics
import SwiftUI

enum MenuBarIconRenderer {
    /// 精修版 18x18pt 极简小水獭模板剪影（高清晰度、自动适配深浅色菜单栏）
    static func otterTemplateIcon() -> NSImage {
        let ptSize = NSSize(width: 18, height: 18)
        let image = NSImage(size: ptSize, flipped: false) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            let s = rect.width / 100.0
            cg.scaleBy(x: s, y: s)

            // 1. 主体剪影：小圆耳 + 饱满水獭圆脸 + 舒展小肩膀
            cg.setFillColor(NSColor.black.cgColor)

            // 两只对称小圆耳（紧贴头顶两侧，轮廓清晰）
            cg.fillEllipse(in: CGRect(x: 11, y: 65, width: 22, height: 22))
            cg.fillEllipse(in: CGRect(x: 67, y: 65, width: 22, height: 22))

            // 饱满圆润的水獭头部
            cg.fillEllipse(in: CGRect(x: 14, y: 27, width: 72, height: 60))

            // 小水獭浮在水面上的身体弧线
            let bodyPath = CGPath(roundedRect: CGRect(x: 18, y: 8, width: 64, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil)
            cg.addPath(bodyPath)
            cg.fillPath()

            // 2. 透明镂空细节（比例针对 18pt 屏幕像素优化，远看清晰不糊）
            cg.setBlendMode(.clear)

            // 亮晶晶的小圆眼
            cg.fillEllipse(in: CGRect(x: 31, y: 56, width: 9.5, height: 9.5))
            cg.fillEllipse(in: CGRect(x: 59.5, y: 56, width: 9.5, height: 9.5))

            // 水獭标志性圆润宽鼻头
            let noseRect = CGRect(x: 41.5, y: 42.5, width: 17, height: 11)
            let nosePath = CGPath(roundedRect: noseRect, cornerWidth: 5.5, cornerHeight: 5.5, transform: nil)
            cg.addPath(nosePath)
            cg.fillPath()

            // 温柔的 W 型微笑
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setLineWidth(4.5)
            cg.setLineCap(.round)
            let smile = CGMutablePath()
            smile.move(to: CGPoint(x: 37, y: 36))
            smile.addQuadCurve(to: CGPoint(x: 50, y: 34.5), control: CGPoint(x: 43.5, y: 30))
            smile.addQuadCurve(to: CGPoint(x: 63, y: 36), control: CGPoint(x: 56.5, y: 30))
            cg.addPath(smile)
            cg.strokePath()

            // 两侧简洁胡须缺口
            cg.setLineWidth(4.0)
            let whiskers = CGMutablePath()
            whiskers.move(to: CGPoint(x: 11, y: 47))
            whiskers.addLine(to: CGPoint(x: 26, y: 45))
            whiskers.move(to: CGPoint(x: 13, y: 37))
            whiskers.addLine(to: CGPoint(x: 26, y: 39))
            whiskers.move(to: CGPoint(x: 89, y: 47))
            whiskers.addLine(to: CGPoint(x: 74, y: 45))
            whiskers.move(to: CGPoint(x: 87, y: 37))
            whiskers.addLine(to: CGPoint(x: 74, y: 39))
            cg.addPath(whiskers)
            cg.strokePath()

            // 水面微波纹（分隔脑袋与水面身体，一眼识别小水獭浮水）
            cg.setLineWidth(4.2)
            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: 22, y: 20))
            wave.addQuadCurve(to: CGPoint(x: 50, y: 20), control: CGPoint(x: 36, y: 26))
            wave.addQuadCurve(to: CGPoint(x: 78, y: 20), control: CGPoint(x: 64, y: 14))
            cg.addPath(wave)
            cg.strokePath()

            return true
        }
        image.isTemplate = true
        return image
    }
}

@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    static let shared = MainWindowController()
    private var window: NSWindow?

    func syncDockIconPolicy(showWhenOpen: Bool) {
        let isWindowVisible = (window?.isVisible == true)
        if showWhenOpen && isWindowVisible {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func show(manager: DockRecentsManager) {
        if manager.showDockIconWhenWindowOpen {
            NSApp.setActivationPolicy(.regular)
        }

        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hostingController = NSHostingController(rootView: MainWindowView(manager: manager))
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 736),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "DockOtter"
        newWindow.titleVisibility = .hidden
        newWindow.titlebarAppearsTransparent = true
        newWindow.isOpaque = false
        newWindow.backgroundColor = .clear
        newWindow.appearance = NSAppearance(named: .vibrantLight)
        newWindow.minSize = NSSize(width: 640, height: 560)
        newWindow.contentViewController = hostingController
        newWindow.setContentSize(NSSize(width: 680, height: 736))
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.center()
        newWindow.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = newWindow
    }

    func windowWillClose(_ notification: Notification) {
        // 关闭主窗口后自动隐藏 Dock 图标，回归顶部菜单栏静默常驻
        NSApp.setActivationPolicy(.accessory)
    }
}

/// 100% 透明无边框圆角菜单栏弹窗控制器（彻底告别 MenuBarExtra 系统灰底）
@MainActor
final class StatusBarPopoverController: NSObject, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var panel: NSPanel?
    private var cancellables = Set<AnyCancellable>()
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var singleClickTask: Task<Void, Never>?
    private var lastClickTime: TimeInterval = 0
    private let menuBarIcon = MenuBarIconRenderer.otterTemplateIcon()
    private let manager: DockRecentsManager

    init(manager: DockRecentsManager) {
        self.manager = manager
        super.init()
        setupStatusItem()
        observeClosedCount()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = menuBarIcon
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(handleStatusBarClick)
            button.sendAction(on: [.leftMouseDown])
        }
        updateBadge()
    }

    private func observeClosedCount() {
        manager.$recentApps
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateBadge()
                self?.resizePopoverIfVisible()
            }
            .store(in: &cancellables)

        manager.$whitelistedApps
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateBadge()
                self?.resizePopoverIfVisible()
            }
            .store(in: &cancellables)

        manager.$lastActionMessage
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.resizePopoverIfVisible()
            }
            .store(in: &cancellables)

        manager.$hasAccessibilityPermission
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.resizePopoverIfVisible()
            }
            .store(in: &cancellables)
    }

    private func updateBadge() {
        guard let button = statusItem.button else { return }
        let count = manager.closedRecentApps.count
        button.title = count > 0 ? " \(count)" : ""
    }

    @objc private func handleStatusBarClick() {
        // 若关闭了“双击直接清理”，单击零延迟直接切换弹窗
        guard manager.doubleClickToCleanEnabled else {
            if let panel, panel.isVisible {
                closePopover()
            } else {
                showPopover()
            }
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let clickCount = NSApp.currentEvent?.clickCount ?? 1
        let isDoubleClick = clickCount >= 2 || (now - lastClickTime) < 0.28
        lastClickTime = now

        if isDoubleClick {
            // 取消待执行的单击，直接一键清理
            singleClickTask?.cancel()
            singleClickTask = nil
            lastClickTime = 0
            closePopover()
            manager.cleanAllClosedApps()
            return
        }

        // 若弹窗当前已打开，单击直接收起并重置时间戳，避免快速再点被误判成双击清理
        if let panel, panel.isVisible {
            lastClickTime = 0
            closePopover()
            return
        }

        // 延迟 0.22 秒确认不是双击，再打开弹窗
        singleClickTask?.cancel()
        singleClickTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let self else { return }
            self.singleClickTask = nil
            self.showPopover()
        }
    }

    func showPopover() {
        manager.refresh()

        let contentView = MenuBarView(
            manager: manager,
            onOpenMainWindow: { [weak self] in
                self?.closePopover()
                MainWindowController.shared.show(manager: DockRecentsManager.shared)
            },
            onEmptyTrash: { [weak self] in
                self?.closePopover()
                TrashManager.shared.confirmAndEmptyTrash(isChinese: DockRecentsManager.shared.l10n.isChinese)
            }
        )

        let hosting = NSHostingController(rootView: contentView)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let fittingSize = hosting.sizeThatFits(in: NSSize(width: 272, height: 600))

        let popoverPanel: NSPanel
        if let existing = panel {
            popoverPanel = existing
            popoverPanel.contentViewController = hosting
        } else {
            let newPanel = NSPanel(
                contentRect: NSRect(origin: .zero, size: fittingSize),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            newPanel.isOpaque = false
            newPanel.backgroundColor = .clear
            newPanel.hasShadow = true
            newPanel.level = .statusBar
            newPanel.collectionBehavior = [.canJoinAllSpaces, .transient]
            newPanel.isMovable = false
            newPanel.delegate = self
            newPanel.contentViewController = hosting
            self.panel = newPanel
            popoverPanel = newPanel
        }

        popoverPanel.setContentSize(fittingSize)
        positionPopover(popoverPanel, size: fittingSize)

        popoverPanel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installGlobalClickMonitor()
    }

    private func positionPopover(_ popoverPanel: NSPanel, size: NSSize) {
        guard let button = statusItem.button, let buttonWindow = button.window else { return }
        let buttonFrame = buttonWindow.frame
        let screenFrame = buttonWindow.screen?.visibleFrame ?? NSScreen.main?.visibleFrame

        var x = buttonFrame.midX - size.width / 2
        if let screenFrame {
            x = min(max(x, screenFrame.minX + 8), screenFrame.maxX - size.width - 8)
        }
        let y = buttonFrame.minY - size.height - 6
        popoverPanel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func resizePopoverIfVisible() {
        guard let panel, panel.isVisible, let hosting = panel.contentViewController as? NSHostingController<MenuBarView> else {
            return
        }
        let newSize = hosting.sizeThatFits(in: NSSize(width: 272, height: 600))
        if abs(panel.frame.height - newSize.height) > 1 {
            panel.setContentSize(newSize)
            positionPopover(panel, size: newSize)
        }
    }

    func closePopover() {
        panel?.orderOut(nil)
        removeGlobalClickMonitor()
    }

    func windowDidResignKey(_ notification: Notification) {
        closePopover()
    }

    private func installGlobalClickMonitor() {
        removeGlobalClickMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover()
            }
        }
        // 支持按 ESC 键关闭菜单栏弹窗
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53, self?.panel?.isVisible == true {
                self?.closePopover()
                return nil
            }
            return event
        }
    }

    private func removeGlobalClickMonitor() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let keyMonitor = localKeyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            localKeyMonitor = nil
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarPopoverController?
    private var hotKeyManager: GlobalHotKeyManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 单实例保护：若已有其他 DockOtter 实例在运行，激活它并退出重复实例
        if let bundleID = Bundle.main.bundleIdentifier {
            let currentPID = ProcessInfo.processInfo.processIdentifier
            let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first { $0.processIdentifier != currentPID && !$0.isTerminated }
            if let existing {
                existing.activate(options: [.activateIgnoringOtherApps])
                NSApp.terminate(nil)
                return
            }
        }

        setupMainMenu()

        Task { @MainActor in
            let manager = DockRecentsManager.shared
            manager.onDockIconPolicyChanged = { showWhenOpen in
                MainWindowController.shared.syncDockIconPolicy(showWhenOpen: showWhenOpen)
            }
            self.statusBarController = StatusBarPopoverController(manager: manager)
            self.hotKeyManager = GlobalHotKeyManager {
                Task { @MainActor in
                    manager.cleanAllClosedApps()
                }
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            Task { @MainActor in
                let manager = DockRecentsManager.shared
                let isLikelyLoginAutoStart = manager.launchAtLoginEnabled && ProcessInfo.processInfo.systemUptime < 90
                if manager.showMainWindowOnLaunch && !isLikelyLoginAutoStart {
                    MainWindowController.shared.show(manager: manager)
                }
            }
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // 1. App 菜单（⌘H / ⌘Q）
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Hide DockOtter", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit DockOtter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 2. 编辑菜单（保证搜索框支持 ⌘Z / ⌘X / ⌘C / ⌘V / ⌘A）
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // 3. 窗口菜单（⌘W / ⌘M）
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in
            MainWindowController.shared.show(manager: DockRecentsManager.shared)
        }
        return true
    }
}

@main
enum DockOtterLauncher {
    @MainActor private static let appDelegate = AppDelegate()

    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.delegate = appDelegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
