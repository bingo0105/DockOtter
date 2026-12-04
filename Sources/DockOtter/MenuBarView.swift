import AppKit
import SwiftUI

/// 呼应小水獭湖水青配色的极简弹簧开关（不受非激活面板失焦褪灰影响）
struct OtterSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                configuration.isOn.toggle()
            }
        } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule()
                    .fill(
                        configuration.isOn
                            ? Color(red: 0.11, green: 0.11, blue: 0.12)
                            : Color(red: 0.88, green: 0.89, blue: 0.91)
                    )
                    .frame(width: 30, height: 17)

                Circle()
                    .fill(Color.white)
                    .shadow(color: Color.black.opacity(0.16), radius: 1.2, x: 0, y: 0.8)
                    .frame(width: 13, height: 13)
                    .padding(2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct MenuBarView: View {
    @ObservedObject var manager: DockRecentsManager
    @ObservedObject private var trashManager = TrashManager.shared
    var onOpenMainWindow: () -> Void = {}
    var onEmptyTrash: () -> Void = {}

    private var l10n: L10n { manager.l10n }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. 极简头部
            HStack(spacing: 8) {
                if let appIcon = NSApp.applicationIconImage {
                    Image(nsImage: appIcon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 24, height: 24)
                }

                Text("DockOtter")
                    .font(.system(size: 13.5, weight: .semibold))

                Spacer()

                if !manager.hasAccessibilityPermission {
                    Button {
                        manager.requestAccessibilityPermission()
                    } label: {
                        Text(l10n.goAuthorize)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.orange.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onEmptyTrash()
                } label: {
                    Image(systemName: trashManager.isEmptyKnown ? "trash" : "trash.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(trashManager.isEmptying || trashManager.isEmptyKnown)
                .help(l10n.emptyTrash)

                Button {
                    manager.refresh()
                    trashManager.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(l10n.refreshHelp)
            }

            // 2. 核心状态 / 一键清理区（干净时为清爽浅绿条，有滞留时为蓝色主按钮）
            if manager.closedRecentApps.isEmpty {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 14))
                    Text(l10n.dockIsClean)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.85))
                    Spacer()
                    Text("⌃⌥⌘D")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(Color.green.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(Color.green.opacity(0.18), lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 9))
            } else {
                Button {
                    manager.cleanAllClosedApps()
                } label: {
                    HStack(spacing: 6) {
                        if manager.isCleaning {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "eraser")
                                .font(.system(size: 12, weight: .medium))
                        }
                        Text(l10n.cleanAllButton(manager.closedRecentApps.count))
                            .font(.system(size: 12.5, weight: .medium))
                        Spacer()
                        Text("⌃⌥⌘D")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.8))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
                    .background(Color(red: 0.11, green: 0.11, blue: 0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(manager.isCleaning)
            }

            if let message = manager.lastActionMessage {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 2)
            }

            // 3. 仅在有滞留应用时展开精简列表
            if !manager.closedRecentApps.isEmpty {
                VStack(spacing: 4) {
                    ForEach(manager.closedRecentApps) { app in
                        HStack(spacing: 8) {
                            Image(nsImage: app.icon)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 19, height: 19)

                            Text(app.name)
                                .font(.system(size: 12.5))
                                .lineLimit(1)

                            Spacer()

                            Button {
                                manager.removeSingleApp(app)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 20, height: 20)
                                    .background(Color.black.opacity(0.05))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .disabled(manager.isCleaning)
                            .help(l10n.remove)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.55))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    }
                }
            }

            // 4. 极简快捷开关 + 底部导航
            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(height: 1)

            VStack(spacing: 9) {
                HStack {
                    Text(l10n.autoCleanTitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary.opacity(0.9))
                    Spacer()
                    Toggle("", isOn: $manager.autoCleanEnabled)
                        .labelsHidden()
                        .toggleStyle(OtterSwitchToggleStyle())
                }

                HStack {
                    Text(l10n.doubleClickMenuIconLabel)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.primary.opacity(0.9))
                    Spacer()
                    Toggle("", isOn: $manager.doubleClickToCleanEnabled)
                        .labelsHidden()
                        .toggleStyle(OtterSwitchToggleStyle())
                }
            }
            .padding(.horizontal, 2)

            Rectangle()
                .fill(Color.black.opacity(0.07))
                .frame(height: 1)

            HStack {
                Button {
                    onOpenMainWindow()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "macwindow")
                            .font(.system(size: 11.5))
                        Text(l10n.openMainWindow)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.primary.opacity(0.85))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    NSApplication.shared.terminate(nil)
                } label: {
                    Text(l10n.quit)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
        }
        .padding(14)
        .frame(width: 272)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 0.6)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .preferredColorScheme(.light)
        .onAppear {
            manager.checkAccessibilityPermission()
            manager.refresh()
            trashManager.refresh()
        }
    }
}
