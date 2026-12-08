import AppKit
import Foundation

@MainActor
final class TrashManager: ObservableObject {
    static let shared = TrashManager()

    @Published private(set) var itemCount: Int?
    @Published private(set) var formattedSize: String?
    @Published private(set) var isEmptying = false
    @Published private(set) var lastMessage: String?

    var isEmptyKnown: Bool { itemCount == 0 }

    private var lastTrashMtime: Date?
    private var messageClearTask: Task<Void, Never>?

    init() { refresh() }

    func refresh(force: Bool = false) {
        let cachedMtime = force ? nil : lastTrashMtime
        Task.detached(priority: .utility) {
            let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
            let mtime = (try? trashURL.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            // 目录未变动时 O(1) 命中缓存，零磁盘遍历
            if let cachedMtime, let mtime, cachedMtime == mtime { return }

            let summary = Self.inspectUserTrash(at: trashURL)
            await MainActor.run {
                self.lastTrashMtime = mtime
                self.itemCount = summary?.count
                self.formattedSize = summary?.sizeText
            }
        }
    }

    func confirmAndEmptyTrash(isChinese: Bool) {
        guard !isEmptying else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = isChinese ? "确定要清空废纸篓吗？" : "Empty the Trash?"
        alert.informativeText = isChinese
            ? "此操作将永久删除废纸篓中的所有项目，且无法撤销。"
            : "This will permanently erase all items in the Trash. You can't undo this action."
        alert.addButton(withTitle: isChinese ? "清空废纸篓" : "Empty Trash").hasDestructiveAction = true
        alert.addButton(withTitle: isChinese ? "取消" : "Cancel")

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        isEmptying = true
        Task.detached(priority: .userInitiated) {
            let result = Self.runFinderEmptyTrash()
            try? await Task.sleep(nanoseconds: 350_000_000)
            await MainActor.run {
                self.isEmptying = false
                self.refresh(force: true)
                if result.success {
                    self.showMessage(isChinese ? "废纸篓已清空" : "Trash emptied")
                } else if let err = result.error, err.contains("-1743") {
                    self.showMessage(isChinese ? "缺少权限：请在「系统设置 → 自动化」允许 DockOtter 控制访达" : "Permission needed: allow DockOtter to control Finder in Automation")
                } else if let err = result.error, err.contains("-128") {
                    self.showMessage(isChinese ? "已取消清空" : "Canceled")
                } else {
                    self.showMessage(isChinese ? "清空未完成：部分文件可能正在被占用或已锁定" : "Could not empty Trash: some items may be in use or locked")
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

    private struct TrashSummary: Sendable { let count: Int; let sizeText: String }

    private nonisolated static func inspectUserTrash(at trashURL: URL) -> TrashSummary? {
        guard let rawUrls = try? FileManager.default.contentsOfDirectory(
            at: trashURL,
            includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey, .isDirectoryKey],
            options: []
        ) else { return nil }

        let urls = rawUrls.filter { $0.lastPathComponent != ".DS_Store" }
        var totalBytes: Int64 = 0
        for url in urls { totalBytes += itemByteSize(at: url) }

        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return TrashSummary(count: urls.count, sizeText: totalBytes > 0 ? formatter.string(fromByteCount: totalBytes) : "")
    }

    private nonisolated static func itemByteSize(at url: URL) -> Int64 {
        guard let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileSizeKey]) else { return 0 }
        guard vals.isDirectory == true else { return Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0) }
        var sum: Int64 = 0, visited = 0
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey], options: [.skipsPackageDescendants]) {
            for case let fileURL as URL in enumerator {
                visited += 1
                if visited > 1000 { break }
                if let rv = try? fileURL.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey]) {
                    sum += Int64(rv.totalFileAllocatedSize ?? rv.fileSize ?? 0)
                }
            }
        }
        return sum
    }

    private nonisolated static func runFinderEmptyTrash() -> (success: Bool, error: String?) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", "tell application \"Finder\" to empty trash"]
        let errPipe = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = errPipe
        do {
            try p.run(); p.waitUntilExit()
            if p.terminationStatus == 0 { return (true, nil) }
            return (false, String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8))
        } catch {
            return (false, error.localizedDescription)
        }
    }
}
