import AppKit
import DockOtterCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared UI Components

struct WhiteFrostedBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    var whiteOverlayOpacity: Double = 0.18

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .vibrantLight)
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.white.withAlphaComponent(whiteOverlayOpacity).cgColor
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) {
        v.material = material
        v.layer?.backgroundColor = NSColor.white.withAlphaComponent(whiteOverlayOpacity).cgColor
    }
}

private struct AppListRow<Trailing: View>: View {
    let icon: NSImage
    let title: String
    let subtitle: String?
    var iconSize: CGFloat = 24
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: iconSize, height: iconSize)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
            Spacer()
            trailing()
        }
        .padding(.vertical, 2)
    }
}

private struct CharcoalButton: View {
    let title: String
    var systemImage: String? = nil
    var isLoading = false
    var height: CGFloat = 28
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if isLoading {
                    ProgressView().controlSize(.small).tint(.white)
                } else if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 11.5, weight: .medium))
                }
                Text(title).font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 11)
            .frame(height: height)
            .background(Color(red: 0.11, green: 0.11, blue: 0.12))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Main Navigation Tabs

enum MainTab: String, CaseIterable, Identifiable {
    case overview, automation, whitelist, general, about
    var id: String { rawValue }

    func title(_ l10n: L10n) -> String {
        switch self {
        case .overview: return l10n.tabOverview
        case .automation: return l10n.tabAutomation
        case .whitelist: return l10n.tabWhitelist
        case .general: return l10n.tabGeneral
        case .about: return l10n.tabAbout
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "sparkles"
        case .automation: return "bolt.badge.clock"
        case .whitelist: return "checkmark.shield"
        case .general: return "gearshape"
        case .about: return "info.circle"
        }
    }

    var tint: Color {
        switch self {
        case .overview: return .blue
        case .automation: return .purple
        case .whitelist: return .green
        case .general: return .gray
        case .about: return .teal
        }
    }
}

// MARK: - Main Window

struct MainWindowView: View {
    @ObservedObject var manager: DockRecentsManager
    @ObservedObject private var updateChecker = UpdateChecker.shared
    @ObservedObject private var trashManager = TrashManager.shared
    @State private var selectedTab: MainTab = .overview
    @State private var isSidebarVisible = true
    @State private var searchText = ""
    @State private var showWhitelistHint = false
    @State private var showLaunchSplash = true

    private var l10n: L10n { manager.l10n }

    var body: some View {
        ZStack(alignment: .topLeading) {
            WhiteFrostedBackground(material: .popover, whiteOverlayOpacity: 0.18).ignoresSafeArea()

            HStack(spacing: 0) {
                if isSidebarVisible {
                    sidebarView
                        .frame(width: 208)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Rectangle().fill(Color.black.opacity(0.07)).frame(width: 1).ignoresSafeArea()
                }

                VStack(spacing: 0) {
                    HStack {
                        if !isSidebarVisible {
                            sidebarToggleButton(show: true).padding(.leading, 76)
                        }
                        Spacer()
                    }
                    .frame(height: 36)

                    detailView.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
            }
            .ignoresSafeArea(.all, edges: .top)

            if showLaunchSplash {
                OtterSplashView(isChinese: l10n.isChinese) { showLaunchSplash = false }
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

    // MARK: - Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                sidebarToggleButton(show: false)
            }
            .frame(height: 36)
            .padding(.trailing, 10)

            HStack(spacing: 10) {
                appIcon(size: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("DockOtter").font(.system(size: 14, weight: .semibold))
                    Text("v\(updateChecker.currentVersion)").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sidebarGroup(l10n.sidebarGroupDock, tabs: [.overview, .automation, .whitelist])
                    sidebarGroup(l10n.sidebarGroupApp, tabs: [.general, .about])
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 0)
            Rectangle().fill(Color.black.opacity(0.06)).frame(height: 1)

            HStack(spacing: 6) {
                Circle().fill(manager.hasAccessibilityPermission ? Color.green : Color.orange).frame(width: 7, height: 7)
                Text(manager.hasAccessibilityPermission ? l10n.statusReady : l10n.statusNeedAuth)
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }

    private func sidebarToggleButton(show: Bool) -> some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) { isSidebarVisible = show }
        } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 26, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(l10n.toggleSidebarHelp)
    }

    private func sidebarGroup(_ title: String, tabs: [MainTab]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.bottom, 2)
            ForEach(tabs) { tab in
                let selected = (selectedTab == tab)
                Button { selectedTab = tab } label: {
                    HStack(spacing: 9) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(tab.tint.gradient)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                        Text(tab.title(l10n)).font(.system(size: 13, weight: selected ? .medium : .regular)).foregroundStyle(.primary)
                        Spacer()
                        if tab == .overview && !manager.closedRecentApps.isEmpty {
                            Text("\(manager.closedRecentApps.count)")
                                .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1)
                                .background(Color.accentColor).clipShape(Capsule())
                        } else if tab == .whitelist && !manager.whitelistedApps.isEmpty {
                            Text("\(manager.whitelistedApps.count)").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        } else if tab == .general && !manager.hasAccessibilityPermission {
                            Circle().fill(Color.orange).frame(width: 7, height: 7)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(selected ? Color.black.opacity(0.08) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Detail Views

    @ViewBuilder
    private var detailView: some View {
        switch selectedTab {
        case .overview: overviewTab
        case .automation: automationTab
        case .whitelist: whitelistTab
        case .general: generalTab
        case .about: aboutTab
        }
    }

    private var overviewTab: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(manager.closedRecentApps.isEmpty ? l10n.dockClean : l10n.foundClosed(manager.closedRecentApps.count)).font(.headline)
                        Text(l10n.keepSummary(running: manager.runningRecentApps.count, ignored: manager.ignoredClosedRecentApps.count))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()

                    Button { manager.refresh(); trashManager.refresh(force: true) } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                            .frame(width: 30, height: 28).background(Color.white)
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.black.opacity(0.09), lineWidth: 0.8))
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain).help(l10n.refreshHelp)

                    if manager.closedRecentApps.isEmpty {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.green)
                            Text(l10n.cleanBadge).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color(red: 0.12, green: 0.56, blue: 0.28))
                        }
                        .padding(.horizontal, 12).frame(height: 28).background(Color.green.opacity(0.12))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.green.opacity(0.22), lineWidth: 0.8))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        CharcoalButton(title: l10n.cleanNow, systemImage: "eraser", isLoading: manager.isCleaning) {
                            manager.cleanAllClosedApps()
                        }
                        .disabled(manager.isCleaning)
                    }
                }
                .padding(.vertical, 4)

                if let msg = manager.lastActionMessage {
                    Label(msg, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.primary)
                }
                if !manager.hasAccessibilityPermission {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.orange)
                        Text(l10n.warnAccessibility).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(l10n.goAuthorize) { manager.requestAccessibilityPermission() }.controlSize(.small)
                    }
                }
            }

            Section(l10n.secClosedApps) {
                if manager.closedRecentApps.isEmpty {
                    Label(l10n.emptyClosedApps, systemImage: "checkmark.seal.fill")
                        .font(.callout).foregroundStyle(.secondary).padding(.vertical, 4)
                } else {
                    ForEach(manager.closedRecentApps) { app in
                        AppListRow(icon: app.icon, title: app.name, subtitle: app.bundleIdentifier) {
                            Button(l10n.ignore) { manager.addToWhitelist(app) }.controlSize(.small).buttonStyle(.bordered).disabled(manager.isCleaning)
                            CharcoalButton(title: l10n.remove, height: 24) { manager.removeSingleApp(app) }.disabled(manager.isCleaning)
                        }
                    }
                }
            }

            if !manager.runningRecentApps.isEmpty {
                Section(l10n.secRunningApps) {
                    ForEach(manager.runningRecentApps) { app in
                        AppListRow(icon: app.icon, title: app.name, subtitle: nil, iconSize: 22) {
                            Text(l10n.running).font(.caption2).foregroundStyle(.green)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(Color.green.opacity(0.12)).clipShape(Capsule())
                        }
                    }
                }
            }

            Section(l10n.secTrash) {
                HStack(spacing: 12) {
                    Image(systemName: trashManager.isEmptyKnown ? "trash" : "trash.fill")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(trashManager.isEmptyKnown ? Color.secondary : Color(red: 0.11, green: 0.11, blue: 0.12))
                        .frame(width: 28, height: 28).background(Color.black.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        if let count = trashManager.itemCount {
                            Text(count == 0 ? l10n.trashIsEmpty : l10n.trashSummary(count: count, size: trashManager.formattedSize)).font(.callout.weight(.medium))
                        } else {
                            Text(l10n.trashReady).font(.callout.weight(.medium))
                        }
                        if let msg = trashManager.lastMessage {
                            Text(msg).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { trashManager.confirmAndEmptyTrash(isChinese: l10n.isChinese) } label: {
                        HStack(spacing: 5) {
                            if trashManager.isEmptying { ProgressView().controlSize(.small) }
                            Text(l10n.emptyTrash).font(.system(size: 12, weight: .medium))
                        }
                        .foregroundStyle(trashManager.isEmptyKnown ? Color.secondary : Color.red)
                        .padding(.horizontal, 11).frame(height: 26)
                        .background(trashManager.isEmptyKnown ? Color.black.opacity(0.04) : Color.red.opacity(0.10))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(trashManager.isEmptyKnown ? Color.black.opacity(0.06) : Color.red.opacity(0.22), lineWidth: 0.8))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    }
                    .buttonStyle(.plain).disabled(trashManager.isEmptying)
                }
                .padding(.vertical, 2)
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden).padding(.top, 4)
    }

    private var automationTab: some View {
        Form {
            Section(l10n.secAutoClean) {
                Toggle(isOn: $manager.autoCleanEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.autoCleanTitle)
                        Text(l10n.autoCleanSub).font(.caption).foregroundStyle(.secondary)
                    }
                }
                LabeledContent(l10n.debounceDelay) {
                    HStack(spacing: 6) {
                        TextField("", value: $manager.autoCleanDelaySeconds, format: .number.precision(.fractionLength(0...1)))
                            .textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing).frame(width: 58)
                        Text(l10n.t("秒", "s")).font(.callout).foregroundStyle(.secondary)
                        Stepper("", value: $manager.autoCleanDelaySeconds, in: 0.5...60.0, step: 0.5).labelsHidden()
                    }
                }
                .disabled(!manager.autoCleanEnabled)
            }

            Section(l10n.secHotkey) {
                LabeledContent(l10n.hotkeyLabel) {
                    Text("⌃ ⌥ ⌘ D").font(.caption.monospaced().weight(.semibold))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 6))
                }
                Toggle(isOn: $manager.doubleClickToCleanEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.doubleClickTitle)
                        Text(l10n.doubleClickSub).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden).padding(.top, 4)
    }

    private var whitelistTab: some View {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filteredWL = q.isEmpty ? manager.whitelistedApps : manager.whitelistedApps.filter {
            $0.name.lowercased().contains(q) || ($0.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
        let filteredAvail = manager.installedApps.filter { app in
            !manager.isWhitelisted(app) && (q.isEmpty || app.name.lowercased().contains(q) || (app.bundleIdentifier?.lowercased().contains(q) ?? false))
        }

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 13))
                TextField(l10n.searchPlaceholder, text: $searchText).textFieldStyle(.plain).font(.system(size: 13))
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain)
                }
                Button { manager.loadInstalledApps(force: true) } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help(l10n.refreshHelp)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.black.opacity(0.05)).clipShape(RoundedRectangle(cornerRadius: 8))
            .padding(.horizontal, 20).padding(.vertical, 6)

            Form {
                Section {
                    if manager.whitelistedApps.isEmpty {
                        Label(l10n.whitelistEmpty, systemImage: "checkmark.shield").font(.callout).foregroundStyle(.secondary).padding(.vertical, 4)
                    } else if filteredWL.isEmpty {
                        Text(l10n.noMatch).font(.callout).foregroundStyle(.secondary).padding(.vertical, 4)
                    } else {
                        ForEach(filteredWL) { item in
                            AppListRow(icon: item.icon, title: item.name, subtitle: item.bundleIdentifier) {
                                Button(l10n.remove) { manager.removeFromWhitelist(item) }.controlSize(.small)
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 5) {
                        Text("\(l10n.secWhitelist) (\(manager.whitelistedApps.count))")
                        Button { showWhitelistHint.toggle() } label: {
                            Image(systemName: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showWhitelistHint, arrowEdge: .bottom) {
                            Text(l10n.whitelistHint).font(.callout).fixedSize(horizontal: false, vertical: true).frame(width: 240).padding(12)
                        }
                        Spacer()
                    }
                }

                Section("\(l10n.secAllApps) (\(filteredAvail.count))") {
                    if manager.isScanningInstalledApps && manager.installedApps.isEmpty {
                        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(l10n.loadingApps).font(.callout).foregroundStyle(.secondary) }.padding(.vertical, 6)
                    } else if filteredAvail.isEmpty {
                        Text(l10n.noMatch).font(.callout).foregroundStyle(.secondary).padding(.vertical, 6)
                    } else {
                        ForEach(filteredAvail) { app in
                            AppListRow(icon: app.icon, title: app.name, subtitle: app.bundleIdentifier) {
                                Button(l10n.add) { manager.addToWhitelist(app) }.buttonStyle(.bordered).controlSize(.small)
                            }
                        }
                    }
                    Button { pickAppsForWhitelist() } label: { Label(l10n.pickOtherApp, systemImage: "folder.badge.plus").font(.callout) }
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
        }
        .onAppear { manager.loadInstalledApps() }
    }

    private var generalTab: some View {
        Form {
            Section(l10n.secStartup) {
                Toggle(isOn: Binding(get: { manager.launchAtLoginEnabled }, set: { manager.setLaunchAtLogin($0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.launchAtLoginTitle)
                        Text(l10n.launchAtLoginSub).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $manager.showMainWindowOnLaunch) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.showWindowOnLaunchTitle)
                        Text(l10n.showWindowOnLaunchSub).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $manager.showDockIconWhenWindowOpen) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.smartDockIconTitle)
                        Text(l10n.smartDockIconSub).font(.caption).foregroundStyle(.secondary)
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
                        Text(l10n.accessibilitySub).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if manager.hasAccessibilityPermission {
                        Label(l10n.authorized, systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout)
                    } else {
                        Button(l10n.openSystemSettings) { manager.requestAccessibilityPermission() }.buttonStyle(.borderedProminent).controlSize(.small)
                    }
                }
                LabeledContent(l10n.showRecentsTitle) {
                    Text(manager.showRecentsEnabled ? l10n.enabled : l10n.disabled).foregroundStyle(manager.showRecentsEnabled ? .green : .orange)
                }
            }
        }
        .formStyle(.grouped).scrollContentBackground(.hidden).padding(.top, 4)
    }

    private var aboutTab: some View {
        VStack(spacing: 16) {
            Spacer()
            appIcon(size: 88)
            VStack(spacing: 4) {
                Text("DockOtter").font(.title.bold())
                Text("v\(updateChecker.currentVersion) · Universal (Apple Silicon & Intel)").font(.caption).foregroundStyle(.secondary)
            }
            Text(l10n.aboutDesc).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)

            switch updateChecker.state {
            case .idle: EmptyView()
            case .checking:
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(l10n.checkingUpdates).font(.caption).foregroundStyle(.secondary) }
            case .upToDate:
                Label(l10n.upToDate, systemImage: "checkmark.circle.fill").font(.caption.weight(.medium)).foregroundStyle(.green)
                    .padding(.horizontal, 10).padding(.vertical, 5).background(Color.green.opacity(0.10)).clipShape(Capsule())
            case .updateAvailable(let info):
                VStack(spacing: 8) {
                    Text(l10n.newVersion(info.version)).font(.callout.weight(.semibold))
                    if !info.releaseNotes.isEmpty {
                        Text(info.releaseNotes).font(.caption).foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.center).frame(maxWidth: 320)
                    }
                    HStack(spacing: 10) {
                        CharcoalButton(title: l10n.installAndRelaunch) { updateChecker.installUpdate(info, isChinese: l10n.isChinese) }
                        Button(l10n.downloadManually) { updateChecker.openDownload(info.downloadURL) }.buttonStyle(.borderless).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(12).background(Color.black.opacity(0.04)).clipShape(RoundedRectangle(cornerRadius: 10))
            case .downloading(let progress):
                VStack(spacing: 6) { ProgressView(value: progress).frame(width: 220); Text(l10n.downloading(Int(progress * 100))).font(.caption).foregroundStyle(.secondary) }
            case .installing:
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(l10n.installingUpdate).font(.caption).foregroundStyle(.secondary) }
            case .failed(let message):
                Text(message).font(.caption).foregroundStyle(.orange)
            }

            HStack(spacing: 10) {
                Button(l10n.checkUpdates) { updateChecker.checkForUpdates(isChinese: l10n.isChinese) }.buttonStyle(.bordered).disabled(updateChecker.state.isBusy)
                Button("GitHub") { NSWorkspace.shared.open(UpdateChecker.repoURL) }.buttonStyle(.bordered)
                Button(l10n.quitApp) { NSApplication.shared.terminate(nil) }.buttonStyle(.bordered)
            }
            .padding(.top, 4)
            Spacer()
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pickAppsForWhitelist() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = l10n.t("添加到白名单", "Add to Whitelist")
        if panel.runModal() == .OK { panel.urls.forEach(manager.addAppURLToWhitelist) }
    }

    private func appIcon(size: CGFloat) -> some View {
        Group {
            if let icon = NSApp.applicationIconImage {
                Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: size, height: size)
            } else {
                Image(systemName: "dock.rectangle").font(.system(size: size * 0.6)).foregroundStyle(.tint)
            }
        }
    }
}
