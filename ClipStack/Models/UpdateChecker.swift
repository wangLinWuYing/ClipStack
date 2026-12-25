import Foundation

struct ReleaseUpdateInfo: Equatable {
    let version: String
    let htmlURL: URL
    let publishedAt: String?
}

enum UpdateCheckResult: Equatable {
    case upToDate(current: String)
    case updateAvailable(ReleaseUpdateInfo)
    case failed(String)
}

enum UpdateChecker {
    static let latestReleaseEndpoint = URL(string: "https://api.github.com/repos/wangLinWuYing/ClipStack/releases/latest")!

    static var currentAppVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    static func checkForUpdates(currentVersion: String = currentAppVersion) async -> UpdateCheckResult {
        var request = URLRequest(url: latestReleaseEndpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ClipStack/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return .failed("GitHub API 响应异常")
            }
            struct GitHubRelease: Decodable {
                let tag_name: String
                let html_url: String
                let published_at: String?
            }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let remoteVersion = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            guard let url = URL(string: release.html_url) else {
                return .failed("无法解析发布链接")
            }
            if isNewer(remote: remoteVersion, current: currentVersion) {
                return .updateAvailable(ReleaseUpdateInfo(version: remoteVersion, htmlURL: url, publishedAt: release.published_at))
            } else {
                return .upToDate(current: currentVersion)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static func isNewer(remote: String, current: String) -> Bool {
        let r = parseSemVer(remote)
        let c = parseSemVer(current)
        let count = max(r.count, c.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let cv = i < c.count ? c[i] : 0
            if rv != cv { return rv > cv }
        }
        return false
    }

    private static func parseSemVer(_ version: String) -> [Int] {
        let cleaned = version
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            .split(separator: "-", maxSplits: 1)
            .first
            .map(String.init) ?? version
        return cleaned.split(separator: ".").map { Int($0) ?? 0 }
    }
}
