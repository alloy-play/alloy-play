import Foundation

/// Metadata describing an available AlloyPlay update published on GitHub Releases.
public struct AppReleaseInfo: Sendable, Equatable {
    public let version: String
    public let tagName: String
    public let releaseURL: URL
    public let dmgDownloadURL: URL?
    public let publishedAt: String?
    public let notes: String?

    public init(
        version: String,
        tagName: String,
        releaseURL: URL,
        dmgDownloadURL: URL? = nil,
        publishedAt: String? = nil,
        notes: String? = nil
    ) {
        self.version = version
        self.tagName = tagName
        self.releaseURL = releaseURL
        self.dmgDownloadURL = dmgDownloadURL
        self.publishedAt = publishedAt
        self.notes = notes
    }

    public var preferredOpenURL: URL {
        dmgDownloadURL ?? releaseURL
    }
}

/// Lightweight GitHub Releases update checker so installed copies of AlloyPlay.app
/// notify users automatically whenever a newer release is published.
public struct AppUpdateChecker: Sendable {
    public let apiURL: URL

    public init(apiURL: URL = AlloyPlayReleaseConfig.latestReleaseAPIURL) {
        self.apiURL = apiURL
    }

    public static func currentAppVersion(bundle: Bundle = .main) -> String {
        if let short = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !short.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return short.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return AlloyPlayReleaseConfig.fallbackAppVersion
    }

    /// Strips any leading `v`/`V` prefix and compares dot-separated numeric components.
    public static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        let lhs = parseVersionComponents(candidate)
        let rhs = parseVersionComponents(current)
        let count = max(lhs.count, rhs.count)
        guard count > 0 else { return false }
        for idx in 0..<count {
            let l = idx < lhs.count ? lhs[idx] : 0
            let r = idx < rhs.count ? rhs[idx] : 0
            if l != r {
                return l > r
            }
        }
        return false
    }

    private static func parseVersionComponents(_ raw: String) -> [Int] {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        // Drop pre-release / build metadata suffix such as -beta.1 or +build
        if let dash = cleaned.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            cleaned = String(cleaned[..<dash])
        }
        return cleaned.split(separator: ".").map { Int($0) ?? 0 }
    }

    public static func parseLatestRelease(
        from data: Data,
        currentVersion: String = currentAppVersion()
    ) throws -> AppReleaseInfo? {
        struct GitHubAsset: Decodable {
            let name: String
            let browser_download_url: String
        }
        struct GitHubRelease: Decodable {
            let tag_name: String
            let html_url: String
            let draft: Bool?
            let prerelease: Bool?
            let published_at: String?
            let body: String?
            let assets: [GitHubAsset]?
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        if release.draft == true { return nil }

        let normalized = release.tag_name.hasPrefix("v") || release.tag_name.hasPrefix("V")
            ? String(release.tag_name.dropFirst())
            : release.tag_name

        guard isNewerVersion(normalized, than: currentVersion),
              let releaseURL = URL(string: release.html_url) else {
            return nil
        }

        let dmgURL = release.assets?
            .first(where: { $0.name.lowercased().hasSuffix(".dmg") })
            .flatMap { URL(string: $0.browser_download_url) }

        return AppReleaseInfo(
            version: normalized,
            tagName: release.tag_name,
            releaseURL: releaseURL,
            dmgDownloadURL: dmgURL,
            publishedAt: release.published_at,
            notes: release.body
        )
    }

    /// Queries GitHub Releases API quietly. Returns `nil` when already up-to-date, offline,
    /// or when no release has been published yet.
    public func checkForUpdate(
        currentVersion: String = AppUpdateChecker.currentAppVersion(),
        timeout: TimeInterval = 8
    ) async -> AppReleaseInfo? {
        do {
            var request = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("AlloyPlay/\(currentVersion) (macOS; Apple Silicon)", forHTTPHeaderField: "User-Agent")

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return try Self.parseLatestRelease(from: data, currentVersion: currentVersion)
        } catch {
            return nil
        }
    }
}
