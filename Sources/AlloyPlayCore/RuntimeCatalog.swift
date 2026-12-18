import Foundation

public enum ArchiveFormat: String, Codable, Sendable {
    case tarXZ = "tar.xz"
    case tarGZ = "tar.gz"
    case tar = "tar"
    case zip = "zip"
    case exe = "exe"
}

public struct CatalogArtifact: Codable, Sendable, Equatable {
    public let version: String
    public let url: URL
    public let mirrors: [URL]
    public let sha256: String?
    public let archiveFormat: ArchiveFormat

    public init(
        version: String,
        url: URL,
        mirrors: [URL] = [],
        sha256: String? = nil,
        archiveFormat: ArchiveFormat
    ) {
        self.version = version
        self.url = url
        self.mirrors = mirrors
        self.sha256 = sha256
        self.archiveFormat = archiveFormat
    }

    public var candidateURLs: [URL] {
        [url] + mirrors
    }
}

public struct RuntimeCatalogComponents: Codable, Sendable, Equatable {
    public let wine: CatalogArtifact
    public let wineMSync: CatalogArtifact?
    public let wineSupport: CatalogArtifact?
    public let dxmt: CatalogArtifact
    public let dxvk: CatalogArtifact?
    public let moltenvk: CatalogArtifact?
    public let steamInstaller: CatalogArtifact?
    public let steamWebHelperWrapper: CatalogArtifact?

    public init(
        wine: CatalogArtifact,
        wineMSync: CatalogArtifact? = nil,
        wineSupport: CatalogArtifact? = nil,
        dxmt: CatalogArtifact,
        dxvk: CatalogArtifact? = nil,
        moltenvk: CatalogArtifact? = nil,
        steamInstaller: CatalogArtifact? = nil,
        steamWebHelperWrapper: CatalogArtifact? = nil
    ) {
        self.wine = wine
        self.wineMSync = wineMSync
        self.wineSupport = wineSupport
        self.dxmt = dxmt
        self.dxvk = dxvk
        self.moltenvk = moltenvk
        self.steamInstaller = steamInstaller
        self.steamWebHelperWrapper = steamWebHelperWrapper
    }
}

public struct RuntimeCatalog: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let channel: String
    public let updatedAt: String
    public let components: RuntimeCatalogComponents

    public init(
        schemaVersion: Int = 1,
        channel: String = "staging",
        updatedAt: String,
        components: RuntimeCatalogComponents
    ) {
        self.schemaVersion = schemaVersion
        self.channel = channel
        self.updatedAt = updatedAt
        self.components = components
    }

    /// Built-in default catalog pointing directly to official upstream CDNs.
    /// Used automatically when no custom CDN catalog URL is configured or if the remote catalog endpoint is offline.
    public static let builtInDefault = RuntimeCatalog(
        schemaVersion: 1,
        channel: "staging",
        updatedAt: "2026-12-17T00:00:00Z",
        components: RuntimeCatalogComponents(
            wine: CatalogArtifact(
                version: "darwin-patched-11.22",
                url: URL(string: "https://github.com/fractuscontext/wine-darwin-nix/releases/download/wine-11.22/wine-11.22-patched.zip")!,
                mirrors: [
                    URL(string: "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.0_1/wine-stable-11.0_1-macos-x64.tar.xz")!
                ],
                archiveFormat: .zip
            ),
            wineMSync: CatalogArtifact(
                version: "wiage-11.13-msync",
                url: URL(string: "https://github.com/dttdrv/mage/releases/download/preview-2026-08-02/wiage-runtime.tar.gz")!,
                mirrors: [],
                archiveFormat: .tarGZ
            ),
            dxmt: CatalogArtifact(
                version: "v0.81",
                url: URL(string: "https://github.com/3Shain/dxmt/releases/download/v0.81/dxmt-v0.81.tar.gz")!,
                archiveFormat: .tarGZ
            ),
            dxvk: CatalogArtifact(
                version: "v1.10.3-20230507-repack",
                url: URL(string: "https://github.com/Gcenx/DXVK-macOS/releases/download/v1.10.3-20230507-repack/dxvk-macOS-async-v1.10.3-20230507-repack.tar.gz")!,
                archiveFormat: .tarGZ
            ),
            moltenvk: CatalogArtifact(
                version: "v1.4.2",
                url: URL(string: "https://github.com/KhronosGroup/MoltenVK/releases/download/v1.4.2/MoltenVK-macos.tar")!,
                archiveFormat: .tar
            ),
            steamInstaller: CatalogArtifact(
                version: "latest",
                url: URL(string: "https://cdn.fastly.steamstatic.com/client/installer/SteamSetup.exe")!,
                mirrors: [
                    URL(string: "https://steamcdn-a.akamaihd.net/client/installer/SteamSetup.exe")!
                ],
                archiveFormat: .exe
            ),
            steamWebHelperWrapper: CatalogArtifact(
                version: "v1",
                url: URL(string: "https://raw.githubusercontent.com/dttdrv/mage/main/tools/steamwebhelper-wrapper/steamwebhelper.exe")!,
                mirrors: [],
                archiveFormat: .exe
            )
        )
    )
}

/// Canonical GitHub repository and distribution endpoints for AlloyPlay.
/// End users receive dynamic runtime updates from `cdn/catalog.json` and
/// automatic release notifications from GitHub Releases.
public enum AlloyPlayReleaseConfig {
    public static let repositoryOwner = "alloy-play"
    public static let repositoryName = "alloy-play"
    public static let repositorySlug = "\(repositoryOwner)/\(repositoryName)"
    public static let fallbackAppVersion = "0.1.0"

    public static let defaultCatalogURL = URL(
        string: "https://raw.githubusercontent.com/\(repositorySlug)/main/cdn/catalog.json"
    )!
    public static let latestReleaseAPIURL = URL(
        string: "https://api.github.com/repos/\(repositorySlug)/releases/latest"
    )!
    public static let releasesPageURL = URL(
        string: "https://github.com/\(repositorySlug)/releases/latest"
    )!
    public static let latestDMGDownloadURL = URL(
        string: "https://github.com/\(repositorySlug)/releases/latest/download/AlloyPlay-arm64.dmg"
    )!
}

public enum CatalogSource: Sendable, Equatable {
    case remoteCDN(URL)
    case builtInFallback(reason: String)
}

public struct CatalogResolution: Sendable, Equatable {
    public let catalog: RuntimeCatalog
    public let source: CatalogSource

    public init(catalog: RuntimeCatalog, source: CatalogSource) {
        self.catalog = catalog
        self.source = source
    }
}

public struct RuntimeCatalogClient: Sendable {
    public let catalogURL: URL?

    public init(
        catalogURL: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        if let catalogURL {
            self.catalogURL = catalogURL
        } else if environment["ALLOYPLAY_OFFLINE_CATALOG"] == "1" {
            self.catalogURL = nil
        } else if let raw = environment["ALLOYPLAY_CATALOG_URL"], !raw.isEmpty, let url = URL(string: raw) {
            self.catalogURL = url
        } else {
            self.catalogURL = AlloyPlayReleaseConfig.defaultCatalogURL
        }
    }

    /// Fetches the runtime catalog JSON from the configured CDN URL, falling back
    /// transparently to the built-in upstream CDN catalog if none is set or unreachable.
    public func resolveCatalog(timeout: TimeInterval = 15) async -> CatalogResolution {
        guard let url = catalogURL else {
            return CatalogResolution(
                catalog: .builtInDefault,
                source: .builtInFallback(reason: "Using default upstream CDN catalog")
            )
        }

        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
            request.setValue("application/json", forHTTPHeaderField: "Accept")

            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return CatalogResolution(
                    catalog: .builtInDefault,
                    source: .builtInFallback(reason: "CDN returned HTTP \(http.statusCode)")
                )
            }

            let catalog = try JSONDecoder().decode(RuntimeCatalog.self, from: data)
            return CatalogResolution(catalog: catalog, source: .remoteCDN(url))
        } catch {
            return CatalogResolution(
                catalog: .builtInDefault,
                source: .builtInFallback(reason: "CDN fetch failed (\(error.localizedDescription))")
            )
        }
    }
}
