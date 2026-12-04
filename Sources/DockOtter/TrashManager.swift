import AppKit
import Foundation

@MainActor
final class TrashManager: ObservableObject {
    static let shared = TrashManager()

    @Published private(set) var itemCount: Int? = nil
    @Published private(set) var formattedSize: String? = nil
    @Published private(set) var isEmptying: Bool = false
    @Published private(set) var lastMessage: String? = nil

    private var messageClearTask: Task<Void, Never>?

    var isEmptyKnown: Bool {
        itemCount == 0
    }

    init() {
        refresh()
    }

    func refresh() {
        Task.detached(priority: .utility) {
            let summary = Self.inspectUserTrash()
            await MainActor.run {
                self.itemCount = summary?.count
                self.formattedSize = summary?.sizeText
            }
        }
    }

    /// 带原生二次确认弹窗的安全清空废纸篓（通过 Finder 执行，保留原生音效并同步刷新 Dock 废纸篓图标）
    func confirmAndEmptyTrash(isChinese: Bool) {
        guard !isEmptying else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = isChinese ? "确定要清空废纸篓吗？" : "Empty the Trash?"
        alert.informativeText = isChinese
            ? "此操作将永久删除废纸篓中的所有项目，且无法撤销。"
            : "This will permanently erase all items in the Trash. You can't undo this action."

        let confirmBtn = alert.addButton(withTitle: isChinese ? "清空废纸篓" : "Empty Trash")
        confirmBtn.hasDestructiveAction = true
        alert.addButton(withTitle: isChinese ? "取消" : "Cancel")

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        isEmptying = true

        Task.detached(priority: .userInitiated) {
            let result = Self.runFinderEmptyTrash()
            try? await Task.sleep(nanoseconds: 350_000_000)
            let summary = Self.inspectUserTrash()

            await MainActor.run {
                self.isEmptying = false
                self.itemCount = summary?.count
                self.formattedSize = summary?.sizeText

                if result.success {
                    self.showMessage(isChinese ? "废纸篓已清空" : "Trash emptied")
                } else if let err = result.error, err.contains("-1743") {
                    self.showMessage(
                        isChinese
                            ? "缺少权限：请在「系统设置 → 隐私与安全性 → 自动化」允许 DockOtter 控制访达"
                            : "Permission needed: allow DockOtter to control Finder in System Settings → Automation"
                    )
                } else if let err = result.error, err.contains("-128") {
                    self.showMessage(isChinese ? "已取消清空" : "Canceled")
                } else {
                    self.showMessage(
                        isChinese
                            ? "清空未完成：部分文件可能正在被占用或已锁定"
                            : "Could not empty Trash: some items may be in use or locked"
                    )
                }
            }
        }
    }

    private func showMessage(_ text: String) {
        lastMessage = text
        messageClearTask?.cancel()
        messageClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.lastMessage = nil
        }
    }

    // MARK: - Helpers

    private struct TrashSummary: Sendable {
        let count: Int
        let sizeText: String
    }

    private nonisolated static func inspectUserTrash() -> TrashSummary? {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        guard let rawUrls = try? FileManager.default.contentsOfDirectory(
            at: trashURL,
            includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey, .isDirectoryKey],
            options: []
        ) else {
            return nil
        }

        // 不跳过用户删除的隐藏文件（如 .env / .gitignore），仅排除系统元数据 .DS_Store
        let urls = rawUrls.filter { $0.lastPathComponent != ".DS_Store" }

        var totalBytes: Int64 = 0
        for url in urls {
            totalBytes += itemByteSize(at: url)
        }

        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        let sizeText = totalBytes > 0 ? formatter.string(fromByteCount: totalBytes) : ""

        return TrashSummary(count: urls.count, sizeText: sizeText)
    }

    private nonisolated static func itemByteSize(at url: URL) -> Int64 {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileSizeKey]) else {
            return 0
        }
        if values.isDirectory == true {
            var sum: Int64 = 0
            if let enumerator = FileManager.default.enumerator(
                at: url,
                includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey],
                options: [.skipsPackageDescendants]
            ) {
                var visited = 0
                for case let fileURL as URL in enumerator {
                    visited += 1
                    if visited > 1500 { break } // 避免超大目录统计卡顿
                    if let rv = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]) {
                        sum += Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0)
                    }
                }
            }
            return sum
        }
        return Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
    }

    private nonisolated static func runFinderEmptyTrash() -> (success: Bool, error: String?) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", "tell application \"Finder\" to empty trash"]
        let errPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                return (true, nil)
            }
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: data, encoding: .utf8)
            return (false, errText)
        } catch {
            return (false, error.localizedDescription)
        }
    }
}
