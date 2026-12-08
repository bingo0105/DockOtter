import AppKit
import DockOtterCore
import Foundation

struct ReleaseUpdateInfo: Equatable {
    let version: String
    let releaseNotes: String
    let downloadURL: URL
    let isDMGAsset: Bool
}

enum UpdateCheckState: Equatable {
    case idle, checking, installing
    case upToDate(currentVersion: String)
    case updateAvailable(ReleaseUpdateInfo)
    case downloading(progress: Double)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }
}

/// 基于 URLSessionDownloadTask 的零拷贝流式下载器（比逐字节异步循环快 100x+）
private final class StreamingDMGDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<URL, Error>?
    private let onProgress: @Sendable (Double) -> Void
    private var session: URLSession?

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func download(from url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            self.continuation = cont
            let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            self.session = session
            session.downloadTask(with: url).resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            onProgress(min(1.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        defer { session.finishTasksAndInvalidate() }
        if let http = downloadTask.response as? HTTPURLResponse {
            guard (200..<300).contains(http.statusCode), http.url?.scheme?.lowercased() == "https" else {
                resumeOnce(throwing: NSError(domain: "DockOtterUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "下载响应无效"]))
                return
            }
        }
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent("DockOtter-update-\(UUID().uuidString).dmg")
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            onProgress(1.0)
            resumeOnce(returning: dest)
        } catch {
            resumeOnce(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { session.finishTasksAndInvalidate() }
        if let error { resumeOnce(throwing: error) }
    }

    private func resumeOnce(returning url: URL) {
        continuation?.resume(returning: url)
        continuation = nil
    }

    private func resumeOnce(throwing error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()
    static let repoURL = URL(string: "https://github.com/bingo0105/DockOtter")!
    static let releasesURL = URL(string: "https://github.com/bingo0105/DockOtter/releases")!

    @Published private(set) var state: UpdateCheckState = .idle

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.0.0"
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let assets: [Asset]?
        struct Asset: Decodable { let name: String; let browser_download_url: String }
    }

    func checkForUpdates(isChinese: Bool) {
        guard !state.isBusy else { return }
        state = .checking
        let localVersion = currentVersion

        Task {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/bingo0105/DockOtter/releases/latest")!, timeoutInterval: 10)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("DockOtter/\(localVersion)", forHTTPHeaderField: "User-Agent")

            do {
                let (data, resp) = try await URLSession.shared.data(for: req)
                guard let http = resp as? HTTPURLResponse else { state = .failed(isChinese ? "网络响应异常" : "Invalid response"); return }
                if http.statusCode == 404 { state = .upToDate(currentVersion: localVersion); return }
                guard (200..<300).contains(http.statusCode) else { state = .failed("HTTP \(http.statusCode)"); return }

                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                let remoteVer = VersionComparator.clean(release.tag_name)
                guard VersionComparator.isNewer(remote: remoteVer, local: localVersion) else {
                    state = .upToDate(currentVersion: localVersion)
                    return
                }

                let dmgURL = release.assets?.first(where: { $0.name.lowercased().hasSuffix(".dmg") }).flatMap { URL(string: $0.browser_download_url) }
                let hasDMG = dmgURL.map(VersionComparator.isTrustedGitHubURL) ?? false
                let fallback = URL(string: release.html_url).flatMap { VersionComparator.isTrustedGitHubURL($0) ? $0 : nil } ?? Self.releasesURL
                state = .updateAvailable(ReleaseUpdateInfo(
                    version: remoteVer,
                    releaseNotes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                    downloadURL: hasDMG ? dmgURL! : fallback,
                    isDMGAsset: hasDMG
                ))
            } catch {
                state = .failed(isChinese ? "无法连接 GitHub，请稍后重试" : "Could not reach GitHub.")
            }
        }
    }

    func openDownload(_ url: URL) {
        if VersionComparator.isTrustedGitHubURL(url) { NSWorkspace.shared.open(url) }
    }

    func installUpdate(_ info: ReleaseUpdateInfo, isChinese: Bool) {
        guard !state.isBusy else { return }
        guard info.isDMGAsset, VersionComparator.isTrustedGitHubURL(info.downloadURL) else { openDownload(info.downloadURL); return }

        let currentAppURL = Bundle.main.bundleURL.standardizedFileURL
        guard currentAppURL.pathExtension == "app" else {
            state = .failed(isChinese ? "当前未从 .app 运行，请手动下载更新" : "Not running from an .app bundle.")
            return
        }
        // 检测 macOS App Translocation 只读隔离路径
        if currentAppURL.path.contains("/AppTranslocation/") || !FileManager.default.isWritableFile(atPath: currentAppURL.deletingLastPathComponent().path) {
            state = .failed(isChinese ? "当前目录受系统只读保护，请先将 DockOtter 拖入「应用程序」后再更新" : "App is in a read-only location. Move DockOtter to Applications first.")
            return
        }

        let parentDir = currentAppURL.deletingLastPathComponent()
        state = .downloading(progress: 0)

        Task { [weak self] in
            guard let self else { return }
            var tempDMG: URL?
            var stagedApp: URL?
            do {
                let downloader = StreamingDMGDownloader { [weak self] p in
                    Task { @MainActor in self?.state = .downloading(progress: p) }
                }
                let dmg = try await downloader.download(from: info.downloadURL)
                tempDMG = dmg
                self.state = .installing

                let staged = try await Task.detached(priority: .userInitiated) {
                    try Self.extractAndStageApp(fromDMG: dmg, intoParentDir: parentDir)
                }.value
                stagedApp = staged
                try? FileManager.default.removeItem(at: dmg)
                tempDMG = nil

                try Self.launchRelaunchHelper(pid: ProcessInfo.processInfo.processIdentifier, target: currentAppURL.path, staged: staged.path)
                NSApplication.shared.terminate(nil)
            } catch {
                if let tempDMG { try? FileManager.default.removeItem(at: tempDMG) }
                if let stagedApp { try? FileManager.default.removeItem(at: stagedApp) }
                self.state = .failed(isChinese ? "自动更新失败：\(error.localizedDescription)" : "Update failed: \(error.localizedDescription)")
            }
        }
    }

    private nonisolated static func extractAndStageApp(fromDMG dmgURL: URL, intoParentDir parentDir: URL) throws -> URL {
        let mount = FileManager.default.temporaryDirectory.appendingPathComponent("DockOtter-mount-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        defer {
            let detach = Process()
            detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            detach.arguments = ["detach", mount.path, "-force", "-quiet"]
            try? detach.run(); detach.waitUntilExit()
            try? FileManager.default.removeItem(at: mount)
        }

        let attach = Process()
        attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attach.arguments = ["attach", dmgURL.path, "-mountpoint", mount.path, "-nobrowse", "-readonly", "-quiet"]
        try attach.run(); attach.waitUntilExit()
        guard attach.terminationStatus == 0 else {
            throw NSError(domain: "DockOtterUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法挂载安装包"])
        }

        let apps = try FileManager.default.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil)
        guard let newApp = apps.first(where: { $0.pathExtension == "app" }),
              AppMetadataCache.bundleIdentifier(forAppURL: newApp) == "com.dockotter.app" else {
            throw NSError(domain: "DockOtterUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "安装包校验失败"])
        }

        let staged = parentDir.appendingPathComponent(".DockOtter-new-\(UUID().uuidString).app")
        try FileManager.default.copyItem(at: newApp, to: staged)
        return staged
    }

    private nonisolated static func launchRelaunchHelper(pid: Int32, target: String, staged: String) throws {
        let script = """
        PID="$1"; TARGET="$2"; STAGED="$3"
        for i in $(seq 1 50); do kill -0 "$PID" 2>/dev/null || break; sleep 0.1; done
        BACKUP="${TARGET}.old.$$"
        if mv "$TARGET" "$BACKUP" 2>/dev/null; then
            if mv "$STAGED" "$TARGET" 2>/dev/null; then rm -rf "$BACKUP"; else mv "$BACKUP" "$TARGET" 2>/dev/null || true; exit 1; fi
        else exit 1; fi
        /usr/bin/xattr -cr "$TARGET" 2>/dev/null || true
        /usr/bin/open "$TARGET"
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script, "_", "\(pid)", target, staged]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
    }
}
