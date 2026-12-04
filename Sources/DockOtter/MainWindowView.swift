import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// 原生 macOS 白色通透磨砂玻璃背景（透过窗口实时模糊背后壁纸）
struct WhiteFrostedBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var whiteOverlayOpacity: Double = 0.42

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .vibrantLight)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.white.withAlphaComponent(whiteOverlayOpacity).cgColor
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = .behindWindow
        nsView.state = .active
        nsView.appearance = NSAppearance(named: .vibrantLight)
        nsView.layer?.backgroundColor = NSColor.white.withAlphaComponent(whiteOverlayOpacity).cgColor
    }
}

enum MainTab: String, CaseIterable, Identifiable {
    case overview
    case automation
    case whitelist
    case general
    case about

    var id: String { rawValue }

    func title(l10n: L10n) -> String {
        switch self {
        case .overview: return l10n.tabOverview
        case .automation: return l10n.tabAutomation
        case .whitelist: return l10n.tabWhitelist
        case .general: return l10n.tabGeneral
        case .about: return l10n.tabAbout
        }
    }

    var systemImage: String {
        switch self {
        case .overview: return "sparkles"
        case .automation: return "bolt.badge.clock"
        case .whitelist: return "checkmark.shield"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }

    var tintColor: Color {
        switch self {
        case .overview: return .blue
        case .automation: return .purple
        case .whitelist: return .green
        case .general: return .gray
        case .about: return .teal
        }
    }
}

struct MainWindowView: View {
    @ObservedObject var manager: DockRecentsManager
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @ObservedObject private var trashManager = TrashManager.shared
    @State private var selectedTab: MainTab = .overview
    @State private var isSidebarVisible: Bool = true
    @State private var whitelistSearchText: String = ""
    @State private var showWhitelistHintPopover: Bool = false
    @State private var showLaunchSplash: Bool = true

    private var l10n: L10n { manager.l10n }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 整窗底层高通透白色磨砂背景（仅在左侧边栏透出）
            WhiteFrostedBackground(material: .popover, whiteOverlayOpacity: 0.18)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                if isSidebarVisible {
                    sidebarView
                        .frame(width: 208)
                        .transition(.move(edge: .leading).combined(with: .opacity))

                    Rectangle()
                        .fill(Color.black.opacity(0.07))
                        .frame(width: 1)
                        .ignoresSafeArea()
                }

                VStack(spacing: 0) {
                    // 顶部轻盈工具栏（与红黄绿三灯同一水平线）
                    HStack(spacing: 8) {
                        if !isSidebarVisible {
                            Button {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                                    isSidebarVisible = true
                                }
                            } label: {
                                Image(systemName: "sidebar.left")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 26, height: 22)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(l10n.toggleSidebarHelp)
                            .padding(.leading, 76)
                        }

                        Spacer()
                    }
                    .frame(height: 36)

                    detailView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
            }
            .ignoresSafeArea(.all, edges: .top)

            if showLaunchSplash {
                OtterSplashView(isChinese: l10n.isChinese) {
                    showLaunchSplash = false
                }
                .ignoresSafeArea()
                .zIndex(10)
            }
        }
        .preferredColorScheme(.light)
        .frame(minWidth: 640, idealWidth: 680, minHeight: 560, idealHeight: 736)
        .onAppear {
            manager.checkAccessibilityPermission()
            manager.refresh()
            trashManager.refresh()
        }
    }

    // MARK: - Left Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            // 顶部折叠按钮（与红黄绿三灯严格水平居中对齐）
            HStack {
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                        isSidebarVisible = false
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(l10n.toggleSidebarHelp)
            }
            .frame(height: 36)
            .padding(.trailing, 10)

            // 品牌头
            HStack(spacing: 10) {
                appIcon(size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("DockOtter")
                        .font(.system(size: 14, weight: .semibold))
                    Text("v\(updateChecker.currentVersion)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 14)

            // 分组导航列表（完全透明，透出统一的白色磨砂底）
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sidebarSection(title: l10n.sidebarGroupDock) {
                        sidebarRow(for: .overview)
                        sidebarRow(for: .automation)
                        sidebarRow(for: .whitelist)
                    }

                    sidebarSection(title: l10n.sidebarGroupApp) {
                        sidebarRow(for: .general)
                        sidebarRow(for: .about)
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 0)

            Rectangle()
                .fill(Color.black.opacity(0.06))
                .frame(height: 1)

            HStack(spacing: 6) {
                Circle()
                    .fill(manager.hasAccessibilityPermission ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(manager.hasAccessibilityPermission ? l10n.statusZeroFlickerReady : l10n.statusNeedAccessibility)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func sidebarSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)
            content()
        }
    }

    private func sidebarRow(for tab: MainTab) -> some View {
        let isSelected = (selectedTab == tab)
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 9) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(tab.tintColor.gradient)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                Text(tab.title(l10n: l10n))
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(.primary)

                Spacer()

                if tab == .overview && !manager.closedRecentApps.isEmpty {
                    Text("\(manager.closedRecentApps.count)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.accentColor)
                        .clipShape(Capsule())
                } else if tab == .whitelist && !manager.whitelistedApps.isEmpty {
                    Text("\(manager.whitelistedApps.count)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                } else if tab == .general && !manager.hasAccessibilityPermission {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.black.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Detail Router

    @ViewBuilder
    private var detailView: some View {
        switch selectedTab {
        case .overview:
            overviewDetailView
        case .automation:
            automationDetailView
        case .whitelist:
            whitelistDetailView
        case .general:
            generalDetailView
        case .about:
            aboutDetailView
        }
    }

    // MARK: - Tab 1: Overview

    private var overviewDetailView: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(manager.closedRecentApps.isEmpty ? l10n.dockIsClean : l10n.foundClosedApps(manager.closedRecentApps.count))
                            .font(.headline)
                        Text(l10n.keepRunningAndIgnored(running: manager.runningRecentApps.count, ignored: manager.ignoredClosedRecentApps.count))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    Button {
                        manager.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 30, height: 28)
                            .background(Color.white)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.black.opacity(0.09), lineWidth: 0.8)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(l10n.refreshHelp)

                    if manager.closedRecentApps.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.green)
                            Text(l10n.t("已干净", "Clean"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.28))
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(Color.green.opacity(0.12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.green.opacity(0.22), lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Button {
                            manager.cleanAllClosedApps()
                        } label: {
                            HStack(spacing: 5) {
                                if manager.isCleaning {
                                    ProgressView()
                                        .controlSize(.small)
                                        .tint(.white)
                                } else {
                                    Image(systemName: "eraser")
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                Text(l10n.cleanNow)
                                    .font(.system(size: 12.5, weight: .medium))
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .background(Color(red: 0.11, green: 0.11, blue: 0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(manager.isCleaning)
                    }
                }
                .padding(.vertical, 4)

                if let message = manager.lastActionMessage {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        Text(message)
                            .font(.caption)
                    }
                }

                if !manager.hasAccessibilityPermission {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.shield.fill")
                            .foregroundStyle(.orange)
                        Text(l10n.warnAccessibility)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(l10n.goAuthorize) {
                            manager.requestAccessibilityPermission()
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section(l10n.secClosedApps) {
                if manager.closedRecentApps.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                        Text(l10n.emptyClosedApps)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(manager.closedRecentApps) { app in
                        HStack(spacing: 10) {
                            Image(nsImage: app.icon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 24, height: 24)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(app.name)
                                    .font(.callout.weight(.medium))
                                if let bid = app.bundleIdentifier {
                                    Text(bid)
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            Button(l10n.ignore) {
                                manager.addToWhitelist(app)
                            }
                            .controlSize(.small)
                            .buttonStyle(.bordered)
                            .disabled(manager.isCleaning)

                            Button {
                                manager.removeSingleApp(app)
                            } label: {
                                Text(l10n.remove)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Color(red: 0.11, green: 0.11, blue: 0.12))
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(manager.isCleaning)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !manager.runningRecentApps.isEmpty {
                Section(l10n.secRunningApps) {
                    ForEach(manager.runningRecentApps) { app in
                        HStack(spacing: 10) {
                            Image(nsImage: app.icon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 22, height: 22)
                            Text(app.name)
                                .font(.callout)
                            Spacer()
                            Text(l10n.running)
                                .font(.caption2)
                                .foregroundStyle(.green)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                }
            }

            Section(l10n.secTrash) {
                HStack(spacing: 12) {
                    Image(systemName: trashManager.isEmptyKnown ? "trash" : "trash.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(trashManager.isEmptyKnown ? Color.secondary : Color(red: 0.11, green: 0.11, blue: 0.12))
                        .frame(width: 28, height: 28)
                        .background(Color.black.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        if let count = trashManager.itemCount {
                            Text(count == 0 ? l10n.trashIsEmpty : l10n.trashItemsSummary(count: count, size: trashManager.formattedSize))
                                .font(.callout.weight(.medium))
                        } else {
                            Text(l10n.trashReady)
                                .font(.callout.weight(.medium))
                        }
                        if let msg = trashManager.lastMessage {
                            Text(msg)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button {
                        trashManager.confirmAndEmptyTrash(isChinese: l10n.isChinese)
                    } label: {
                        HStack(spacing: 5) {
                            if trashManager.isEmptying {
                                ProgressView()
                                    .controlSize(.small)
                            }
                            Text(l10n.emptyTrash)
                                .font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(trashManager.isEmptyKnown ? Color.secondary : Color.red)
                        .padding(.horizontal, 11)
                        .frame(height: 26)
                        .background(trashManager.isEmptyKnown ? Color.black.opacity(0.04) : Color.red.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(trashManager.isEmptyKnown ? Color.black.opacity(0.06) : Color.red.opacity(0.22), lineWidth: 0.8)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(trashManager.isEmptying)
                }
                .padding(.vertical, 2)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(.top, 4)
    }

    // MARK: - Tab 2: Automation

    private var automationDetailView: some View {
        Form {
            Section(l10n.secAutoClean) {
                Toggle(isOn: $manager.autoCleanEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.autoCleanTitle)
                        Text(l10n.autoCleanSub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                LabeledContent(l10n.debounceDelay) {
                    HStack(spacing: 6) {
                        TextField(
                            "",
                            value: $manager.autoCleanDelaySeconds,
                            format: .number.precision(.fractionLength(0...1))
                        )
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 58)

                        Text(l10n.t("秒", "s"))
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        Stepper(
                            "",
                            value: $manager.autoCleanDelaySeconds,
                            in: 0.5...60.0,
                            step: 0.5
                        )
                        .labelsHidden()
                    }
                }
                .disabled(!manager.autoCleanEnabled)
            }

            Section(l10n.secHotkey) {
                LabeledContent(l10n.hotkeyLabel) {
                    Text("⌃ ⌥ ⌘ D")
                        .font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }

                Toggle(isOn: $manager.doubleClickToCleanEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.doubleClickMenuIconLabel)
                        Text(l10n.doubleClickMenuIconSub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(.top, 4)
    }

    // MARK: - Tab 3: Whitelist

    private var filteredWhitelistedApps: [WhitelistedApp] {
        let q = whitelistSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return manager.whitelistedApps }
        return manager.whitelistedApps.filter { item in
            item.name.lowercased().contains(q)
                || (item.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
    }

    private var filteredAvailableApps: [InstalledApp] {
        let q = whitelistSearchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return manager.installedApps.filter { app in
            guard !manager.isInstalledAppWhitelisted(app) else { return false }
            guard !q.isEmpty else { return true }
            return app.name.lowercased().contains(q)
                || (app.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
    }

    private var whitelistDetailView: some View {
        VStack(spacing: 0) {
            // 顶部搜索框
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 13))
                TextField(l10n.searchAppsPlaceholder, text: $whitelistSearchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !whitelistSearchText.isEmpty {
                    Button {
                        whitelistSearchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    manager.loadInstalledApps(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(l10n.refreshHelp)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 6)

            Form {
                // 上方置顶区域：已加入白名单的应用
                Section {
                    if manager.whitelistedApps.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.shield")
                                .foregroundStyle(.secondary)
                            Text(l10n.whitelistEmpty)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else if filteredWhitelistedApps.isEmpty {
                        Text(l10n.noMatchingApps)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    } else {
                        ForEach(filteredWhitelistedApps) { item in
                            HStack(spacing: 10) {
                                Image(nsImage: item.icon)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 24, height: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.name)
                                        .font(.callout.weight(.medium))
                                    if let bid = item.bundleIdentifier {
                                        Text(bid)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                Spacer()
                                Button(l10n.remove) {
                                    manager.removeFromWhitelist(item)
                                }
                                .controlSize(.small)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    HStack(spacing: 5) {
                        Text("\(l10n.secWhitelist) (\(manager.whitelistedApps.count))")
                        Button {
                            showWhitelistHintPopover.toggle()
                        } label: {
                            Image(systemName: "exclamationmark.circle")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showWhitelistHintPopover, arrowEdge: .bottom) {
                            Text(l10n.whitelistHint)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(width: 240)
                                .padding(12)
                        }
                        Spacer()
                    }
                }

                // 下方列表区域：本机全部已安装应用（一键加入即置顶到上面）
                Section {
                    if manager.isScanningInstalledApps && manager.installedApps.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(l10n.loadingApps)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                    } else if filteredAvailableApps.isEmpty {
                        Text(l10n.noMatchingApps)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(filteredAvailableApps) { app in
                            HStack(spacing: 10) {
                                Image(nsImage: app.icon)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 24, height: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(app.name)
                                        .font(.callout.weight(.medium))
                                    if let bid = app.bundleIdentifier {
                                        Text(bid)
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                Spacer()
                                Button(l10n.addToWhitelistAction) {
                                    manager.addInstalledAppToWhitelist(app)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    Button {
                        pickAppsForWhitelist()
                    } label: {
                        Label(l10n.pickOtherApp, systemImage: "folder.badge.plus")
                            .font(.callout)
                    }
                } header: {
                    Text("\(l10n.secAllInstalledApps) (\(filteredAvailableApps.count))")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .onAppear {
            manager.loadInstalledApps()
        }
    }

    private func pickAppsForWhitelist() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = l10n.t("添加到白名单", "Add to Whitelist")

        if panel.runModal() == .OK {
            for url in panel.urls {
                manager.addAppURLToWhitelist(url)
            }
        }
    }

    // MARK: - Tab 4: General

    private var generalDetailView: some View {
        Form {
            Section(l10n.secStartup) {
                Toggle(
                    isOn: Binding(
                        get: { manager.launchAtLoginEnabled },
                        set: { manager.setLaunchAtLogin($0) }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.launchAtLoginTitle)
                        Text(l10n.launchAtLoginSub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: $manager.showMainWindowOnLaunch) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.showWindowOnLaunchTitle)
                        Text(l10n.showWindowOnLaunchSub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: $manager.showDockIconWhenWindowOpen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.smartDockIconTitle)
                        Text(l10n.smartDockIconSub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Picker(l10n.languageTitle, selection: $manager.appLanguage) {
                    Text(l10n.languageSystem).tag(AppLanguage.system)
                    Text("简体中文").tag(AppLanguage.zhHans)
                    Text("English").tag(AppLanguage.en)
                }
            }

            Section(l10n.secPermissions) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.accessibilityTitle)
                        Text(l10n.accessibilitySub)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if manager.hasAccessibilityPermission {
                        Label(l10n.authorized, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .font(.callout)
                    } else {
                        Button(l10n.openSystemSettings) {
                            manager.requestAccessibilityPermission()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }

                LabeledContent(l10n.showRecentsTitle) {
                    Text(manager.showRecentsEnabled ? l10n.enabled : l10n.disabled)
                        .foregroundStyle(manager.showRecentsEnabled ? .green : .orange)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding(.top, 4)
    }

    // MARK: - Tab 5: About

    private var aboutDetailView: some View {
        VStack(spacing: 16) {
            Spacer()

            appIcon(size: 88)

            VStack(spacing: 4) {
                Text("DockOtter")
                    .font(.title.bold())
                Text("v\(updateChecker.currentVersion) · Universal (Apple Silicon & Intel)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(l10n.aboutDesc)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            // 在线更新状态反馈
            switch updateChecker.state {
            case .idle:
                EmptyView()
            case .checking:
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text(l10n.checkingUpdates)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .upToDate:
                Label(l10n.upToDate, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.10))
                    .clipShape(Capsule())
            case .updateAvailable(let info):
                VStack(spacing: 8) {
                    Text(l10n.newVersionFound(info.version))
                        .font(.callout.weight(.semibold))
                    if !info.releaseNotes.isEmpty {
                        Text(info.releaseNotes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 320)
                    }
                    HStack(spacing: 10) {
                        Button {
                            updateChecker.installUpdate(info, isChinese: l10n.isChinese)
                        } label: {
                            Text(l10n.installAndRelaunch)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .background(Color(red: 0.11, green: 0.11, blue: 0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        .buttonStyle(.plain)

                        Button(l10n.downloadManually) {
                            updateChecker.openDownload(info.downloadURL)
                        }
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .background(Color.black.opacity(0.04))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            case .downloading(let progress):
                VStack(spacing: 6) {
                    ProgressView(value: progress)
                        .frame(width: 220)
                    Text(l10n.downloadingUpdate(Int(progress * 100)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .installing:
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text(l10n.installingUpdate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .failed(let message):
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            HStack(spacing: 10) {
                Button(l10n.checkUpdates) {
                    updateChecker.checkForUpdates(isChinese: l10n.isChinese)
                }
                .buttonStyle(.bordered)
                .disabled(
                    updateChecker.state == .checking
                        || updateChecker.state == .installing
                        || { if case .downloading = updateChecker.state { return true }; return false }()
                )

                Button("GitHub") {
                    NSWorkspace.shared.open(UpdateChecker.repoURL)
                }
                .buttonStyle(.bordered)

                Button(l10n.quitApp) {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Helpers

    private func appIcon(size: CGFloat) -> some View {
        Group {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
            } else {
                Image(systemName: "dock.rectangle")
                    .font(.system(size: size * 0.6))
                    .foregroundStyle(.tint)
            }
        }
    }
}
