import AppKit
import Foundation

struct ReleaseUpdateInfo: Equatable {
    let version: String
    let releaseNotes: String
    let downloadURL: URL
    let isDMGAsset: Bool
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(ReleaseUpdateInfo)
    case downloading(progress: Double)
    case installing
    case failed(String)
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    static let repoOwner = "bingo0105"
    static let repoName = "DockOtter"
    static let repoURL = URL(string: "https://github.com/bingo0105/DockOtter")!
    static let releasesURL = URL(string: "https://github.com/bingo0105/DockOtter/releases")!

    @Published private(set) var state: UpdateCheckState = .idle

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.0"
    }

    private struct GitHubRelease: Decodable {
        let tag_name: String
        let html_url: String
        let body: String?
        let assets: [Asset]?

        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
    }

    func checkForUpdates(isChinese: Bool) {
        if case .checking = state { return }
        if case .downloading = state { return }
        if case .installing = state { return }
        state = .checking

        let localVersion = currentVersion
        guard let apiURL = URL(string: "https://api.github.com/repos/\(Self.repoOwner)/\(Self.repoName)/releases/latest") else {
            state = .failed(isChinese ? "更新地址无效" : "Invalid update URL")
            return
        }

        Task {
            var request = URLRequest(url: apiURL, timeoutInterval: 10)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("DockOtter/\(localVersion)", forHTTPHeaderField: "User-Agent")

            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    self.state = .failed(isChinese ? "网络响应异常" : "Invalid network response")
                    return
                }

                if http.statusCode == 404 {
                    self.state = .upToDate(currentVersion: localVersion)
                    return
                }

                guard (200..<300).contains(http.statusCode) else {
                    self.state = .failed(isChinese ? "检查失败（HTTP \(http.statusCode)）" : "Check failed (HTTP \(http.statusCode))")
                    return
                }

                let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
                let remoteVersion = Self.cleanVersion(release.tag_name)

                if Self.isNewerVersion(remote: remoteVersion, local: Self.cleanVersion(localVersion)) {
                    let dmgAssetURL = release.assets?
                        .first(where: { $0.name.lowercased().hasSuffix(".dmg") })
                        .flatMap { URL(string: $0.browser_download_url) }

                    let fallbackURL = URL(string: release.html_url) ?? Self.releasesURL
                    let hasDMG = (dmgAssetURL != nil) && Self.isTrustedGitHubURL(dmgAssetURL!)
                    let safeURL = hasDMG ? dmgAssetURL! : (Self.isTrustedGitHubURL(fallbackURL) ? fallbackURL : Self.releasesURL)

                    let info = ReleaseUpdateInfo(
                        version: remoteVersion,
                        releaseNotes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        downloadURL: safeURL,
                        isDMGAsset: hasDMG
                    )
                    self.state = .updateAvailable(info)
                } else {
                    self.state = .upToDate(currentVersion: localVersion)
                }
            } catch {
                self.state = .failed(isChinese ? "无法连接 GitHub，请稍后重试" : "Could not reach GitHub. Please try again.")
            }
        }
    }

    func openDownload(_ url: URL) {
        guard Self.isTrustedGitHubURL(url) else { return }
        NSWorkspace.shared.open(url)
    }

    /// 应用内直接下载 DMG、静默挂载校验、原子替换当前 .app 并自动重启
    func installUpdate(_ info: ReleaseUpdateInfo, isChinese: Bool) {
        // 防重入锁：下载或安装进行中时忽略重复点击
        if case .downloading = state { return }
        if case .installing = state { return }
        if case .checking = state { return }

        guard info.isDMGAsset, Self.isTrustedGitHubURL(info.downloadURL) else {
            openDownload(info.downloadURL)
            return
        }

        let currentAppURL = Bundle.main.bundleURL.standardizedFileURL
        guard currentAppURL.pathExtension == "app" else {
            state = .failed(isChinese ? "当前未从 .app 运行，请手动下载更新" : "Not running from an .app bundle. Please download manually.")
            return
        }

        let parentDir = currentAppURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parentDir.path) else {
            state = .failed(isChinese ? "当前目录只读，请先将 DockOtter 拖入「应用程序」后再在线更新" : "App location is read-only. Move DockOtter to Applications first.")
            return
        }

        state = .downloading(progress: 0.0)

        Task { [weak self] in
            guard let self else { return }
            var tempDMGURL: URL?
            var stagedAppURL: URL?
            do {
                let dmgURL = try await self.downloadDMG(from: info.downloadURL) { [weak self] progress in
                    Task { @MainActor in
                        self?.state = .downloading(progress: progress)
                    }
                }
                tempDMGURL = dmgURL

                self.state = .installing

                let staged = try await Task.detached(priority: .userInitiated) {
                    try Self.extractAndStageApp(fromDMG: dmgURL, intoParentDir: parentDir)
                }.value
                stagedAppURL = staged

                try? FileManager.default.removeItem(at: dmgURL)
                tempDMGURL = nil

                // 启动脱离进程脚本：等待当前进程退出 → 原子替换 .app → 清理隔离属性 → 重新打开新版
                try Self.launchRelaunchHelper(
                    currentPID: ProcessInfo.processInfo.processIdentifier,
                    targetAppPath: currentAppURL.path,
                    stagedAppPath: staged.path
                )

                NSApplication.shared.terminate(nil)
            } catch {
                // 失败路径统一清理临时文件，避免残留垃圾
                if let tempDMGURL { try? FileManager.default.removeItem(at: tempDMGURL) }
                if let stagedAppURL { try? FileManager.default.removeItem(at: stagedAppURL) }
                self.state = .failed(isChinese ? "自动更新失败：\(error.localizedDescription)" : "Update failed: \(error.localizedDescription)")
            }
        }
    }

    // MARK: - Download with Progress

    private func downloadDMG(from url: URL, onProgress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let (bytes, response) = try await URLSession.shared.bytes(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "DockOtterUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "下载失败"])
        }
        // 校验重定向后的最终响应仍为 HTTPS
        if let finalURL = http.url, finalURL.scheme?.lowercased() != "https" {
            throw NSError(domain: "DockOtterUpdater", code: 5, userInfo: [NSLocalizedDescriptionKey: "不安全的下载链接"])
        }

        let expectedLength = http.expectedContentLength
        let tempDMG = FileManager.default.temporaryDirectory
            .appendingPathComponent("DockOtter-update-\(UUID().uuidString).dmg")

        FileManager.default.createFile(atPath: tempDMG.path, contents: nil)
        let handle = try FileHandle(forWritingTo: tempDMG)
        defer { try? handle.close() }

        var downloaded: Int64 = 0
        var buffer = Data()
        buffer.reserveCapacity(65536)

        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= 65536 {
                try handle.write(contentsOf: buffer)
                downloaded += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if expectedLength > 0 {
                    onProgress(min(1.0, Double(downloaded) / Double(expectedLength)))
                }
            }
        }

        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            downloaded += Int64(buffer.count)
        }
        onProgress(1.0)
        return tempDMG
    }

    // MARK: - Mount DMG & Stage App

    private nonisolated static func extractAndStageApp(fromDMG dmgURL: URL, intoParentDir parentDir: URL) throws -> URL {
        let mountPoint = FileManager.default.temporaryDirectory
            .appendingPathComponent("DockOtter-mount-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)

        defer {
            let detach = Process()
            detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            detach.arguments = ["detach", mountPoint.path, "-force", "-quiet"]
            try? detach.run()
            detach.waitUntilExit()
            try? FileManager.default.removeItem(at: mountPoint)
        }

        let attach = Process()
        attach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attach.arguments = ["attach", dmgURL.path, "-mountpoint", mountPoint.path, "-nobrowse", "-readonly", "-quiet"]
        try attach.run()
        attach.waitUntilExit()
        guard attach.terminationStatus == 0 else {
            throw NSError(domain: "DockOtterUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法挂载安装包"])
        }

        let contents = try FileManager.default.contentsOfDirectory(at: mountPoint, includingPropertiesForKeys: nil)
        guard let newAppURL = contents.first(where: { $0.pathExtension == "app" }) else {
            throw NSError(domain: "DockOtterUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "安装包中未找到应用"])
        }

        // 校验 Bundle Identifier，防止误装非本应用
        let newBundleID = Bundle(url: newAppURL)?.bundleIdentifier
        guard newBundleID == "com.dockotter.app" else {
            throw NSError(domain: "DockOtterUpdater", code: 4, userInfo: [NSLocalizedDescriptionKey: "应用签名标识校验失败"])
        }

        let stagedURL = parentDir.appendingPathComponent(".DockOtter-new-\(UUID().uuidString).app")
        try FileManager.default.copyItem(at: newAppURL, to: stagedURL)
        return stagedURL
    }

    /// 通过位置参数安全传递给 /bin/sh（零命令注入风险）
    private nonisolated static func launchRelaunchHelper(currentPID: Int32, targetAppPath: String, stagedAppPath: String) throws {
        let script = """
        PID="$1"
        TARGET="$2"
        STAGED="$3"
        for i in $(seq 1 50); do
            if ! kill -0 "$PID" 2>/dev/null; then
                break
            fi
            sleep 0.1
        done
        BACKUP="${TARGET}.old.$$"
        if mv "$TARGET" "$BACKUP" 2>/dev/null; then
            if mv "$STAGED" "$TARGET" 2>/dev/null; then
                rm -rf "$BACKUP"
            else
                mv "$BACKUP" "$TARGET" 2>/dev/null || true
                exit 1
            fi
        else
            exit 1
        fi
        /usr/bin/xattr -cr "$TARGET" 2>/dev/null || true
        /usr/bin/open "$TARGET"
        """

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "_", "\(currentPID)", targetAppPath, stagedAppPath]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    // MARK: - Helpers

    private static func isTrustedGitHubURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host.hasSuffix(".github.com")
            || host.hasSuffix(".githubusercontent.com")
    }

    private static func cleanVersion(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
        // 剥离 -beta.1 / +build 等后缀，确保核心语义版本号准确比较
        return trimmed.split(whereSeparator: { $0 == "-" || $0 == "+" }).first.map(String.init) ?? trimmed
    }

    private static func isNewerVersion(remote: String, local: String) -> Bool {
        let rParts = remote.split(separator: ".").map { Int($0) ?? 0 }
        let lParts = local.split(separator: ".").map { Int($0) ?? 0 }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l {
                return r > l
            }
        }
        return false
    }
}
