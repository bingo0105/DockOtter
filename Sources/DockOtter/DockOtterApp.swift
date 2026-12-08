import AppKit
import Combine
import CoreGraphics
import DockOtterCore
import SwiftUI

enum MenuBarIconRenderer {
    static func otterTemplateIcon() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.scaleBy(x: rect.width / 100.0, y: rect.width / 100.0)
            cg.setFillColor(NSColor.black.cgColor)

            for r in [CGRect(x: 11, y: 65, width: 22, height: 22), CGRect(x: 67, y: 65, width: 22, height: 22), CGRect(x: 14, y: 27, width: 72, height: 60)] {
                cg.fillEllipse(in: r)
            }
            cg.addPath(CGPath(roundedRect: CGRect(x: 18, y: 8, width: 64, height: 30), cornerWidth: 15, cornerHeight: 15, transform: nil))
            cg.fillPath()

            cg.setBlendMode(.clear)
            cg.fillEllipse(in: CGRect(x: 31, y: 56, width: 9.5, height: 9.5))
            cg.fillEllipse(in: CGRect(x: 59.5, y: 56, width: 9.5, height: 9.5))
            cg.addPath(CGPath(roundedRect: CGRect(x: 41.5, y: 42.5, width: 17, height: 11), cornerWidth: 5.5, cornerHeight: 5.5, transform: nil))
            cg.fillPath()

            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setLineCap(.round)
            let strokes: [(CGFloat, (CGMutablePath) -> Void)] = [
                (4.5, { p in p.move(to: .init(x: 37, y: 36)); p.addQuadCurve(to: .init(x: 50, y: 34.5), control: .init(x: 43.5, y: 30)); p.addQuadCurve(to: .init(x: 63, y: 36), control: .init(x: 56.5, y: 30)) }),
                (4.0, { p in
                    for (a, b) in [((11.0, 47.0), (26.0, 45.0)), ((13.0, 37.0), (26.0, 39.0)), ((89.0, 47.0), (74.0, 45.0)), ((87.0, 37.0), (74.0, 39.0))] {
                        p.move(to: .init(x: a.0, y: a.1)); p.addLine(to: .init(x: b.0, y: b.1))
                    }
                }),
                (4.2, { p in p.move(to: .init(x: 22, y: 20)); p.addQuadCurve(to: .init(x: 50, y: 20), control: .init(x: 36, y: 26)); p.addQuadCurve(to: .init(x: 78, y: 20), control: .init(x: 64, y: 14)) })
            ]
            for (width, build) in strokes {
                let p = CGMutablePath(); build(p)
                cg.setLineWidth(width); cg.addPath(p); cg.strokePath()
            }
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
        if showWhenOpen && window?.isVisible == true {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func show(manager: DockRecentsManager) {
        if manager.showDockIconWhenWindowOpen { NSApp.setActivationPolicy(.regular) }
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 736), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.title = "DockOtter"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isOpaque = false
        w.backgroundColor = .clear
        w.appearance = NSAppearance(named: .vibrantLight)
        w.minSize = NSSize(width: 640, height: 560)
        w.contentViewController = NSHostingController(rootView: MainWindowView(manager: manager))
        w.setContentSize(NSSize(width: 680, height: 736))
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = w
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

@MainActor
final class StatusBarPopoverController: NSObject, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var panel: NSPanel?
    private var cancellables = Set<AnyCancellable>()
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var singleClickTask: Task<Void, Never>?
    private var lastClickTime: TimeInterval = 0
    private let manager: DockRecentsManager

    init(manager: DockRecentsManager) {
        self.manager = manager
        super.init()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let btn = statusItem.button {
            btn.image = MenuBarIconRenderer.otterTemplateIcon()
            btn.imagePosition = .imageLeading
            btn.target = self
            btn.action = #selector(handleClick)
            btn.sendAction(on: [.leftMouseDown])
        }
        updateBadge()

        Publishers.MergeMany(
            manager.$recentApps.map { _ in () }.eraseToAnyPublisher(),
            manager.$whitelistedApps.map { _ in () }.eraseToAnyPublisher(),
            manager.$lastActionMessage.map { _ in () }.eraseToAnyPublisher(),
            manager.$hasAccessibilityPermission.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] in
            self?.updateBadge()
            self?.resizeIfVisible()
        }
        .store(in: &cancellables)
    }

    private func updateBadge() {
        let count = manager.closedRecentApps.count
        statusItem.button?.title = count > 0 ? " \(count)" : ""
    }

    @objc private func handleClick() {
        guard manager.doubleClickToCleanEnabled else {
            panel?.isVisible == true ? closePopover() : showPopover()
            return
        }

        let now = ProcessInfo.processInfo.systemUptime
        let isDouble = (NSApp.currentEvent?.clickCount ?? 1) >= 2 || (now - lastClickTime) < 0.28
        lastClickTime = now

        if isDouble {
            singleClickTask?.cancel(); singleClickTask = nil; lastClickTime = 0
            closePopover()
            manager.cleanAllClosedApps()
            return
        }

        if panel?.isVisible == true {
            lastClickTime = 0
            closePopover()
            return
        }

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
        let view = MenuBarView(
            manager: manager,
            onOpenMainWindow: { [weak self] in self?.closePopover(); MainWindowController.shared.show(manager: DockRecentsManager.shared) },
            onEmptyTrash: { [weak self] in self?.closePopover(); TrashManager.shared.confirmAndEmptyTrash(isChinese: DockRecentsManager.shared.l10n.isChinese) }
        )
        let hosting = NSHostingController(rootView: view)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        let size = hosting.sizeThatFits(in: NSSize(width: 272, height: 600))

        let p = panel ?? {
            let np = NSPanel(contentRect: .init(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            np.isOpaque = false; np.backgroundColor = .clear; np.hasShadow = true
            np.level = .statusBar; np.collectionBehavior = [.canJoinAllSpaces, .transient]
            np.isMovable = false; np.delegate = self
            self.panel = np
            return np
        }()

        p.contentViewController = hosting
        p.setContentSize(size)
        position(p, size: size)
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installMonitors()
    }

    func closePopover() {
        panel?.orderOut(nil)
        removeMonitors()
    }

    func windowDidResignKey(_ notification: Notification) { closePopover() }

    private func position(_ p: NSPanel, size: NSSize) {
        guard let bw = statusItem.button?.window else { return }
        var x = bw.frame.midX - size.width / 2
        if let sf = bw.screen?.visibleFrame ?? NSScreen.main?.visibleFrame {
            x = min(max(x, sf.minX + 8), sf.maxX - size.width - 8)
        }
        p.setFrameOrigin(NSPoint(x: x, y: bw.frame.minY - size.height - 6))
    }

    private func resizeIfVisible() {
        guard let p = panel, p.isVisible, let h = p.contentViewController as? NSHostingController<MenuBarView> else { return }
        let newSize = h.sizeThatFits(in: NSSize(width: 272, height: 600))
        if abs(p.frame.height - newSize.height) > 1 {
            p.setContentSize(newSize)
            position(p, size: newSize)
        }
    }

    private func installMonitors() {
        removeMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                // 避免点击状态栏图标自身时与 button.action 竞态
                if let bw = self?.statusItem.button?.window, bw.frame.contains(NSEvent.mouseLocation) { return }
                self?.closePopover()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53, self?.panel?.isVisible == true { self?.closePopover(); return nil }
            return event
        }
    }

    private func removeMonitors() {
        if let m = globalClickMonitor { NSEvent.removeMonitor(m); globalClickMonitor = nil }
        if let k = localKeyMonitor { NSEvent.removeMonitor(k); localKeyMonitor = nil }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBarController: StatusBarPopoverController?
    private var hotKeyManager: GlobalHotKeyManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bid = Bundle.main.bundleIdentifier,
           let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            .first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && !$0.isTerminated }) {
            existing.activate(options: [.activateIgnoringOtherApps])
            NSApp.terminate(nil)
            return
        }

        setupMainMenu()
        Task { @MainActor in
            let manager = DockRecentsManager.shared
            manager.onDockIconPolicyChanged = { MainWindowController.shared.syncDockIconPolicy(showWhenOpen: $0) }
            self.statusBarController = StatusBarPopoverController(manager: manager)
            self.hotKeyManager = GlobalHotKeyManager { Task { @MainActor in manager.cleanAllClosedApps() } }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            Task { @MainActor in
                let m = DockRecentsManager.shared
                if m.showMainWindowOnLaunch && !(m.launchAtLoginEnabled && ProcessInfo.processInfo.systemUptime < 90) {
                    MainWindowController.shared.show(manager: m)
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in MainWindowController.shared.show(manager: DockRecentsManager.shared) }
        return true
    }

    private func setupMainMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem(); let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Hide DockOtter", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit DockOtter", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; menu.addItem(appItem)

        let editItem = NSMenuItem(); let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu; menu.addItem(editItem)

        let winItem = NSMenuItem(); let winMenu = NSMenu(title: "Window")
        winMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = winMenu; menu.addItem(winItem)
        NSApp.mainMenu = menu
    }
}

@main
enum DockOtterLauncher {
    @MainActor private static let appDelegate = AppDelegate()
    @MainActor static func main() {
        let app = NSApplication.shared
        app.delegate = appDelegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
