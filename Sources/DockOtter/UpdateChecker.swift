import AppKit
import Foundation

struct ReleaseUpdateInfo: Equatable {
    let version: String
    let releaseNotes: String
    let downloadURL: URL
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(ReleaseUpdateInfo)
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
        guard state != .checking else { return }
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

                // 仓库尚未发布任何 Release 时返回 404，视为当前已是最新版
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
                    let candidateURL = dmgAssetURL ?? fallbackURL
                    let safeURL = Self.isTrustedGitHubURL(candidateURL) ? candidateURL : Self.releasesURL

                    let info = ReleaseUpdateInfo(
                        version: remoteVersion,
                        releaseNotes: (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                        downloadURL: safeURL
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

    private static func isTrustedGitHubURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else {
            return false
        }
        return host == "github.com"
            || host.hasSuffix(".github.com")
            || host.hasSuffix(".githubusercontent.com")
    }

    private static func cleanVersion(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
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
