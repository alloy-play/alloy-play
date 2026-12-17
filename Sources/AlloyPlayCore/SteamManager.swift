import Foundation

public struct SteamLaunchOptions: Sendable, Equatable {
    public var gamepadUI: Bool
    public var disableCEFSandbox: Bool
    public var disableCEFGPU: Bool
    public var backend: GraphicsBackend
    public var enableMetalHUD: Bool
    public var extraSteamArgs: [String]

    public init(
        gamepadUI: Bool = true,
        disableCEFSandbox: Bool = true,
        disableCEFGPU: Bool = false,
        backend: GraphicsBackend = .dxmt,
        enableMetalHUD: Bool = false,
        extraSteamArgs: [String] = []
    ) {
        self.gamepadUI = gamepadUI
        self.disableCEFSandbox = disableCEFSandbox
        self.disableCEFGPU = disableCEFGPU
        self.backend = backend
        self.enableMetalHUD = enableMetalHUD
        self.extraSteamArgs = extraSteamArgs
    }

    public func buildSteamArguments() -> [String] {
        var args: [String] = []
        if gamepadUI {
            args.append("-gamepadui")
        }
        if disableCEFSandbox {
            args.append("-no-cef-sandbox")
        }
        if disableCEFGPU {
            args.append("-cef-disable-gpu")
        }
        args.append(contentsOf: extraSteamArgs)
        return args
    }
}

public enum SteamInstallStage: String, Sendable {
    case resolvingCatalog
    case downloadingInstaller
    case runningSilentInstall
    case verifyingInstallation
    case ready
}

public struct SteamInstallProgress: Sendable, Equatable {
    public let stage: SteamInstallStage
    public let message: String
    public let fractionCompleted: Double
    public let bytesDownloaded: Int64?
    public let totalBytes: Int64?

    public init(
        stage: SteamInstallStage,
        message: String,
        fractionCompleted: Double,
        bytesDownloaded: Int64? = nil,
        totalBytes: Int64? = nil
    ) {
        self.stage = stage
        self.message = message
        self.fractionCompleted = min(max(fractionCompleted, 0), 1)
        self.bytesDownloaded = bytesDownloaded
        self.totalBytes = totalBytes
    }
}

public struct SteamStatus: Sendable, Equatable {
    public let prefixName: String
    public let isInstalled: Bool
    public let executablePath: String
    public let steamAppsPath: String
    public let installedGames: [SteamAppManifest]
}

public enum SteamError: LocalizedError, Sendable {
    case catalogMissingSteamInstaller
    case installerDownloadFailed(String)
    case silentInstallFailed(exitCode: Int32, stderr: String)
    case steamExecutableNotFoundAfterInstall(URL)
    case steamNotInstalled(String)

    public var errorDescription: String? {
        switch self {
        case .catalogMissingSteamInstaller:
            return "Runtime catalog does not define a Steam installer URL."
        case .installerDownloadFailed(let detail):
            return "Failed to download SteamSetup.exe from Valve CDN: \(detail)"
        case .silentInstallFailed(let code, let stderr):
            let tail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "SteamSetup.exe silent install failed (exit \(code))\(tail.isEmpty ? "" : ": \(tail)")"
        case .steamExecutableNotFoundAfterInstall(let url):
            return "Steam installer exited cleanly, but steam.exe was not found at \(url.path)."
        case .steamNotInstalled(let prefix):
            return "Steam is not installed in prefix '\(prefix)'. Install Steam first."
        }
    }
}

public struct SteamManager: Sendable {
    private let paths: AlloyPlayPaths
    private let catalogClient: RuntimeCatalogClient
    private let runner: WineProcessRunner
    private let manifestParser: SteamManifestParser

    public init(
        paths: AlloyPlayPaths = AlloyPlayPaths(),
        catalogClient: RuntimeCatalogClient = RuntimeCatalogClient(),
        runner: WineProcessRunner? = nil,
        manifestParser: SteamManifestParser = SteamManifestParser()
    ) {
        self.paths = paths
        self.catalogClient = catalogClient
        self.runner = runner ?? WineProcessRunner(paths: paths)
        self.manifestParser = manifestParser
    }

    public func steamDirectoryURL(inPrefix prefixName: String = "default") -> URL {
        paths.prefixDirectory(named: prefixName)
            .appendingPathComponent("drive_c/Program Files (x86)/Steam", isDirectory: true)
    }

    public func steamExecutableURL(inPrefix prefixName: String = "default") -> URL {
        steamDirectoryURL(inPrefix: prefixName).appendingPathComponent("steam.exe", isDirectory: false)
    }

    public func steamAppsURL(inPrefix prefixName: String = "default") -> URL {
        steamDirectoryURL(inPrefix: prefixName).appendingPathComponent("steamapps", isDirectory: true)
    }

    public func isSteamInstalled(inPrefix prefixName: String = "default") -> Bool {
        FileManager.default.fileExists(atPath: steamExecutableURL(inPrefix: prefixName).path)
    }

    public func status(inPrefix prefixName: String = "default") -> SteamStatus {
        let exeURL = steamExecutableURL(inPrefix: prefixName)
        let appsURL = steamAppsURL(inPrefix: prefixName)
        let installed = FileManager.default.fileExists(atPath: exeURL.path)
        let games = installed ? manifestParser.scanSteamAppsDirectory(appsURL) : []
        return SteamStatus(
            prefixName: prefixName,
            isInstalled: installed,
            executablePath: exeURL.path,
            steamAppsPath: appsURL.path,
            installedGames: games
        )
    }

    /// Downloads official SteamSetup.exe from Valve CDN (with mirror fallback) and runs a silent NSIS install (/S).
    public func installSteam(
        inPrefix prefixName: String = "default",
        forceReinstall: Bool = false,
        onProgress: (@Sendable (SteamInstallProgress) -> Void)? = nil
    ) async throws -> SteamStatus {
        let fm = FileManager.default
        let exeURL = steamExecutableURL(inPrefix: prefixName)

        if !forceReinstall && fm.fileExists(atPath: exeURL.path) {
            onProgress?(SteamInstallProgress(
                stage: .ready,
                message: "Steam is already installed",
                fractionCompleted: 1.0
            ))
            return status(inPrefix: prefixName)
        }

        // Ensure runtime + prefix exist before running installer
        let bootstrapper = RuntimeBootstrapper(paths: paths, catalogClient: catalogClient)
        _ = try await bootstrapper.ensureReady(
            options: BootstrapOptions(initializeDefaultPrefix: true)
        )

        onProgress?(SteamInstallProgress(
            stage: .resolvingCatalog,
            message: "Resolving Steam installer URL from CDN catalog...",
            fractionCompleted: 0.05
        ))

        let resolution = await catalogClient.resolveCatalog()
        guard let steamArtifact = resolution.catalog.components.steamInstaller else {
            throw SteamError.catalogMissingSteamInstaller
        }

        let downloadsDir = paths.runtimeDirectory.appendingPathComponent(".downloads", isDirectory: true)
        try fm.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
        let installerURL = downloadsDir.appendingPathComponent("SteamSetup.exe")
        defer { try? fm.removeItem(at: installerURL) }

        try await downloadSteamInstaller(
            artifact: steamArtifact,
            destination: installerURL,
            onChunk: { downloaded, expected in
                let ratio = (expected != nil && expected! > 0)
                    ? min(Double(downloaded) / Double(expected!), 1.0)
                    : 0.5
                onProgress?(SteamInstallProgress(
                    stage: .downloadingInstaller,
                    message: "Downloading SteamSetup.exe from Valve CDN...",
                    fractionCompleted: 0.08 + ratio * 0.42,
                    bytesDownloaded: downloaded,
                    totalBytes: expected
                ))
            }
        )

        onProgress?(SteamInstallProgress(
            stage: .runningSilentInstall,
            message: "Installing Steam silently into prefix '\(prefixName)'...",
            fractionCompleted: 0.60
        ))

        // NSIS silent install switch (/S) installs cleanly into C:\Program Files (x86)\Steam without UI prompts.
        let installOptions = LaunchOptions(
            backend: .wined3d,
            enableMetalHUD: false,
            extraEnvironment: ["WINEDLLOVERRIDES": "winemenubuilder.exe=d;mscoree=d;mshtml=d"]
        )
        let result = try runner.runWine(
            prefixName: prefixName,
            arguments: [installerURL.path, "/S"],
            options: installOptions,
            captureOutput: true
        )

        if result.exitCode != 0 {
            throw SteamError.silentInstallFailed(exitCode: result.exitCode, stderr: result.stderr)
        }

        _ = try? runner.waitPrefix(prefixName: prefixName)

        onProgress?(SteamInstallProgress(
            stage: .verifyingInstallation,
            message: "Verifying Steam installation...",
            fractionCompleted: 0.90
        ))

        guard fm.fileExists(atPath: exeURL.path) else {
            throw SteamError.steamExecutableNotFoundAfterInstall(exeURL)
        }

        // Configure per-app Wine registry overrides so Chromium/steamwebhelper.exe
        // uses stable builtin WineD3D (MoltenVK) while games launched by Steam still use DXMT/Metal.
        configureSteamWebHelperOverrides(inPrefix: prefixName)

        // Ensure steamapps directory exists for .acf scanning
        try fm.createDirectory(at: steamAppsURL(inPrefix: prefixName), withIntermediateDirectories: true)

        onProgress?(SteamInstallProgress(
            stage: .ready,
            message: "Steam installed and ready for Gaming Mode",
            fractionCompleted: 1.0
        ))

        return status(inPrefix: prefixName)
    }

    /// Prepares Wine registry DLL overrides for Steam + games.
    /// - When using a patched Wine build with bundled DXMT + remote swapchain (e.g. `wine-patched-11.22`),
    ///   clears stale per-app overrides so both Steam Big Picture (`-gamepadui`) and games render on DXMT Metal GPU.
    /// - On unpatched Wine builds, isolates `steamwebhelper.exe` to builtin WineD3D.
    public func configureSteamWebHelperOverrides(
        inPrefix prefixName: String = "default",
        gameBackend: GraphicsBackend = .dxmt
    ) {
        let regOptions = LaunchOptions(backend: .wined3d)

        // Prevent Steam from silently autostarting on background `wineboot -u` calls.
        _ = try? runner.runWine(
            prefixName: prefixName,
            arguments: ["reg", "delete", #"HKCU\Software\Microsoft\Windows\CurrentVersion\Run"#, "/v", "Steam", "/f"],
            options: regOptions,
            captureOutput: true
        )

        if let manifest = try? runner.loadManifest(), manifest.hasBundledDXMT {
            // Only remove stale graphics-layer overrides; preserve game redist overrides (e.g. d3dcompiler_43).
            for dll in ["d3d10core", "d3d11", "dxgi", "winemetal", "d3d9"] {
                _ = try? runner.runWine(
                    prefixName: prefixName,
                    arguments: ["reg", "delete", #"HKCU\Software\Wine\DllOverrides"#, "/v", dll, "/f"],
                    options: regOptions,
                    captureOutput: true
                )
            }
            // Disable Steam's in-game overlay DLLs: gameoverlayrenderer calls
            // ID3D11DeviceContext1::SwapDeviceContextState, which stalls/crashes
            // DX11 games under DXMT on macOS.
            for overlayDll in ["gameoverlayrenderer", "gameoverlayrenderer64"] {
                _ = try? runner.runWine(
                    prefixName: prefixName,
                    arguments: ["reg", "add", #"HKCU\Software\Wine\DllOverrides"#, "/v", overlayDll, "/t", "REG_SZ", "/d", "", "/f"],
                    options: regOptions,
                    captureOutput: true
                )
            }
            for app in ["steamwebhelper.exe", "steam.exe"] {
                _ = try? runner.runWine(
                    prefixName: prefixName,
                    arguments: ["reg", "delete", #"HKCU\Software\Wine\AppDefaults\\#(app)"#, "/f"],
                    options: regOptions,
                    captureOutput: true
                )
            }
            return
        }

        let globalKey = #"HKCU\Software\Wine\DllOverrides"#
        let globalOverrides: [(String, String)]
        switch gameBackend {
        case .dxmt:
            globalOverrides = [
                ("d3d10core", "native"),
                ("d3d11", "native"),
                ("dxgi", "native"),
                ("winemetal", "builtin")
            ]
        case .dxvk:
            globalOverrides = [
                ("d3d9", "native"),
                ("d3d10core", "native"),
                ("d3d11", "native"),
                ("dxgi", "native")
            ]
        case .d3dmetal:
            globalOverrides = [
                ("d3d11", "native"),
                ("d3d12", "native"),
                ("dxgi", "native")
            ]
        case .wined3d:
            globalOverrides = [
                ("d3d10core", "builtin"),
                ("d3d11", "builtin"),
                ("dxgi", "builtin")
            ]
        }

        for (dll, mode) in globalOverrides {
            _ = try? runner.runWine(
                prefixName: prefixName,
                arguments: ["reg", "add", globalKey, "/v", dll, "/t", "REG_SZ", "/d", mode, "/f"],
                options: regOptions,
                captureOutput: true
            )
        }

        for app in ["steamwebhelper.exe", "steam.exe"] {
            let key = #"HKCU\Software\Wine\AppDefaults\\#(app)\DllOverrides"#
            for dll in ["d3d11", "dxgi", "d3d10core"] {
                _ = try? runner.runWine(
                    prefixName: prefixName,
                    arguments: ["reg", "add", key, "/v", dll, "/t", "REG_SZ", "/d", "builtin", "/f"],
                    options: regOptions,
                    captureOutput: true
                )
            }
        }
    }

    /// Reads the latest non-empty status line from Steam's `logs/bootstrap_log.txt` (useful during first-run client update).
    public func latestBootstrapLogLine(inPrefix prefixName: String = "default") -> String? {
        let logURL = steamDirectoryURL(inPrefix: prefixName).appendingPathComponent("logs/bootstrap_log.txt")
        guard let text = try? String(contentsOf: logURL, encoding: .utf8) else { return nil }
        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .last { !$0.isEmpty }
    }

    /// Launches the real Windows Steam Client (`steam.exe -gamepadui`) asynchronously and returns its Process handle.
    @discardableResult
    public func launchSteam(
        inPrefix prefixName: String = "default",
        options: SteamLaunchOptions = SteamLaunchOptions()
    ) throws -> Process {
        let exeURL = steamExecutableURL(inPrefix: prefixName)
        guard FileManager.default.fileExists(atPath: exeURL.path) else {
            throw SteamError.steamNotInstalled(prefixName)
        }

        configureSteamWebHelperOverrides(inPrefix: prefixName, gameBackend: options.backend)

        let wineArgs = [exeURL.path] + options.buildSteamArguments()
        let hasBundledDXMT = (try? runner.loadManifest().hasBundledDXMT) ?? false

        var extraEnv: [String: String] = [
            "STEAM_DISABLE_BROWSER_SANDBOX": "1",
            "SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD": "1"
        ]
        if !hasBundledDXMT {
            extraEnv["WINEDLLOVERRIDES"] = "winemenubuilder.exe=d;winedbg.exe=d"
        }

        let launchOptions = LaunchOptions(
            backend: options.backend,
            enableMetalHUD: options.enableMetalHUD,
            enableMsync: true,
            extraEnvironment: extraEnv
        )

        return try runner.spawnWine(
            prefixName: prefixName,
            arguments: wineArgs,
            options: launchOptions,
            workingDirectory: steamDirectoryURL(inPrefix: prefixName)
        )
    }

    private func downloadSteamInstaller(
        artifact: CatalogArtifact,
        destination: URL,
        onChunk: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws {
        var lastError = "No Valve CDN URLs available"
        for candidateURL in artifact.candidateURLs {
            do {
                var request = URLRequest(url: candidateURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 180)
                request.setValue("AlloyPlay/0.1 (macOS; Apple Silicon)", forHTTPHeaderField: "User-Agent")
                let (tempURL, response) = try await DownloadSessionRunner.download(request: request, onProgress: onChunk)

                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    try? FileManager.default.removeItem(at: tempURL)
                    lastError = "\(candidateURL.absoluteString): HTTP \(http.statusCode)"
                    continue
                }

                if let expected = artifact.sha256, !expected.isEmpty {
                    let ok = try RuntimeBootstrapper.verifySHA256(of: tempURL, expectedHex: expected)
                    if !ok {
                        try? FileManager.default.removeItem(at: tempURL)
                        lastError = "SHA-256 mismatch from \(candidateURL.absoluteString)"
                        continue
                    }
                }

                let fm = FileManager.default
                if fm.fileExists(atPath: destination.path) {
                    try fm.removeItem(at: destination)
                }
                try fm.moveItem(at: tempURL, to: destination)
                return
            } catch {
                lastError = "\(candidateURL.absoluteString): \(error.localizedDescription)"
            }
        }
        throw SteamError.installerDownloadFailed(lastError)
    }
}
