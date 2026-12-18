import Foundation
import Darwin

public struct SteamLibraryGame: Sendable, Equatable, Identifiable {
    public let manifest: SteamAppManifest
    public let compat: GameCompatibilityReport
    public let artwork: GameArtworkPaths

    public var id: Int { manifest.appID }

    public init(manifest: SteamAppManifest, compat: GameCompatibilityReport, artwork: GameArtworkPaths) {
        self.manifest = manifest
        self.compat = compat
        self.artwork = artwork
    }
}

public struct GameLaunchResult: @unchecked Sendable {
    public let appID: Int
    public let process: Process
    public let appliedArguments: [String]
    public let backend: GraphicsBackend
    public let metalHUDEnabled: Bool

    public init(
        appID: Int,
        process: Process,
        appliedArguments: [String],
        backend: GraphicsBackend,
        metalHUDEnabled: Bool
    ) {
        self.appID = appID
        self.process = process
        self.appliedArguments = appliedArguments
        self.backend = backend
        self.metalHUDEnabled = metalHUDEnabled
    }
}

public struct SteamLaunchOptions: Sendable, Equatable {
    public var gamepadUI: Bool
    public var disableCEFSandbox: Bool
    public var disableCEFGPU: Bool
    public var backend: GraphicsBackend
    public var wineEngine: WineEngine
    public var enableMetalHUD: Bool
    public var fpsCap: Int?
    public var metalFXScale: Double?
    public var extraSteamArgs: [String]

    public init(
        gamepadUI: Bool = false,
        disableCEFSandbox: Bool = true,
        disableCEFGPU: Bool = false,
        backend: GraphicsBackend = .dxmt,
        wineEngine: WineEngine = .msync,
        enableMetalHUD: Bool = false,
        fpsCap: Int? = nil,
        metalFXScale: Double? = nil,
        extraSteamArgs: [String] = []
    ) {
        self.gamepadUI = gamepadUI
        self.disableCEFSandbox = disableCEFSandbox
        self.disableCEFGPU = disableCEFGPU
        self.backend = backend
        self.wineEngine = wineEngine
        self.enableMetalHUD = enableMetalHUD
        self.fpsCap = fpsCap
        self.metalFXScale = metalFXScale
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
        gameBackend: GraphicsBackend = .dxmt,
        wineEngine: WineEngine = .msync
    ) {
        let regOptions = LaunchOptions(backend: .wined3d, wineEngine: wineEngine)

        // Prevent Steam from silently autostarting on background `wineboot -u` calls.
        _ = try? runner.runWine(
            prefixName: prefixName,
            arguments: ["reg", "delete", #"HKCU\Software\Microsoft\Windows\CurrentVersion\Run"#, "/v", "Steam", "/f"],
            options: regOptions,
            captureOutput: true
        )

        // Disable Steam's in-game overlay DLLs in all engine configurations:
        // gameoverlayrenderer calls ID3D11DeviceContext1::SwapDeviceContextState, which stalls/crashes DX11 games under DXMT.
        for overlayDll in ["gameoverlayrenderer", "gameoverlayrenderer64"] {
            _ = try? runner.runWine(
                prefixName: prefixName,
                arguments: ["reg", "add", #"HKCU\Software\Wine\DllOverrides"#, "/v", overlayDll, "/t", "REG_SZ", "/d", "", "/f"],
                options: regOptions,
                captureOutput: true
            )
        }

        if let manifest = (try? runner.loadManifest())?.resolved(for: wineEngine), manifest.hasBundledDXMT {
            // Only remove stale graphics-layer overrides; preserve game redist overrides (e.g. d3dcompiler_43).
            for dll in ["d3d10core", "d3d11", "dxgi", "winemetal", "d3d9"] {
                _ = try? runner.runWine(
                    prefixName: prefixName,
                    arguments: ["reg", "delete", #"HKCU\Software\Wine\DllOverrides"#, "/v", dll, "/f"],
                    options: regOptions,
                    captureOutput: true
                )
            }
            for app in ["steamwebhelper.exe", "steamwebhelper_real.exe", "steam.exe"] {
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

        for app in ["steamwebhelper.exe", "steamwebhelper_real.exe", "steam.exe"] {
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

    private static let wrapperMarkerBytes = Data("MAGE-STEAMWEBHELPER-WRAPPER".utf8)

    public static func fileContainsWrapperMarker(at url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return false }
        return data.range(of: wrapperMarkerBytes) != nil
    }

    private func setImmutableFlag(_ locked: Bool, at url: URL) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/chflags")
        proc.arguments = [locked ? "uchg" : "nouchg", url.path]
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
        proc.waitUntilExit()
    }

    /// Installs or restores the single-process `steamwebhelper.exe` wrapper inside `Steam/bin/cef/cef.win64`.
    /// - When `enable == true` (Wiage MSync engine, which lacks DXMT cross-process remote layers),
    ///   backs up Valve's original `steamwebhelper.exe` once to `steamwebhelper_real.exe` (never backing up
    ///   a wrapper binary to prevent fork loops), deploys the wrapper, and locks it with `uchg`.
    /// - When `enable == false` (Standard `wine-patched-11.22` with `WineRemoteMetalLayer`),
    ///   unlocks and restores Valve's original `steamwebhelper_real.exe`.
    @discardableResult
    public func configureSteamWebHelperWrapper(
        inPrefix prefixName: String = "default",
        enable: Bool
    ) -> Bool {
        let fm = FileManager.default
        let cefDir = steamDirectoryURL(inPrefix: prefixName)
            .appendingPathComponent("bin/cef/cef.win64", isDirectory: true)
        let targetExe = cefDir.appendingPathComponent("steamwebhelper.exe", isDirectory: false)
        let realBackup = cefDir.appendingPathComponent("steamwebhelper_real.exe", isDirectory: false)

        guard fm.fileExists(atPath: cefDir.path) else { return false }

        if !enable {
            setImmutableFlag(false, at: targetExe)
            if fm.fileExists(atPath: realBackup.path), !Self.fileContainsWrapperMarker(at: realBackup) {
                try? fm.removeItem(at: targetExe)
                try? fm.copyItem(at: realBackup, to: targetExe)
            }
            return true
        }

        // Ensure cached wrapper binary exists (auto-fetch tiny 91 KB binary if upgrading an existing install).
        let cachedWrapper = paths.steamWebHelperWrapperURL
        if !fm.fileExists(atPath: cachedWrapper.path),
           let artifact = RuntimeCatalog.builtInDefault.components.steamWebHelperWrapper {
            try? fm.createDirectory(at: cachedWrapper.deletingLastPathComponent(), withIntermediateDirectories: true)
            let dl = Process()
            dl.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
            dl.arguments = ["-fsSL", "--max-time", "20", artifact.url.absoluteString, "-o", cachedWrapper.path]
            dl.standardOutput = FileHandle.nullDevice
            dl.standardError = FileHandle.nullDevice
            try? dl.run()
            dl.waitUntilExit()
        }

        guard fm.fileExists(atPath: cachedWrapper.path),
              Self.fileContainsWrapperMarker(at: cachedWrapper),
              fm.fileExists(atPath: targetExe.path) else {
            return false
        }

        setImmutableFlag(false, at: targetExe)

        // Back up Valve's real binary exactly once, refusing if target is already a wrapper.
        if !fm.fileExists(atPath: realBackup.path) {
            guard !Self.fileContainsWrapperMarker(at: targetExe) else {
                return false
            }
            do {
                try fm.copyItem(at: targetExe, to: realBackup)
            } catch {
                return false
            }
        }

        // Extra fork-loop guard: never proceed if backup somehow contains wrapper marker.
        guard !Self.fileContainsWrapperMarker(at: realBackup) else {
            return false
        }

        do {
            try fm.removeItem(at: targetExe)
            try fm.copyItem(at: cachedWrapper, to: targetExe)
            setImmutableFlag(true, at: targetExe)
            // Clear any interrupted pending Steam client update manifests (not .installed/.manifest)
            // so Steam does not loop trying to extract over the uchg-locked wrapper on startup.
            let packageDir = steamDirectoryURL(inPrefix: prefixName).appendingPathComponent("package", isDirectory: true)
            for pending in ["steam_client_win64", "steam_client_win32"] {
                try? fm.removeItem(at: packageDir.appendingPathComponent(pending))
            }
            return true
        } catch {
            return false
        }
    }

    /// Removes stale Chromium `Singleton*` / `*.lock` files left by previous Wine sessions so single-process CEF starts cleanly.
    public func cleanStaleSteamHTMLCacheLocks(inPrefix prefixName: String = "default") {
        let fm = FileManager.default
        let usersDir = paths.prefixDirectory(named: prefixName).appendingPathComponent("drive_c/users", isDirectory: true)
        guard let users = try? fm.contentsOfDirectory(at: usersDir, includingPropertiesForKeys: nil) else { return }
        for userDir in users {
            let htmlCache = userDir.appendingPathComponent("AppData/Local/Steam/htmlcache", isDirectory: true)
            guard let items = try? fm.contentsOfDirectory(at: htmlCache, includingPropertiesForKeys: nil) else { continue }
            for item in items {
                let name = item.lastPathComponent
                if name.hasPrefix("Singleton") || name.hasSuffix(".lock") {
                    try? fm.removeItem(at: item)
                }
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

    /// Writes `<prefix>/drive_c/dxmt.conf` so games inherit global FPS Cap & MetalFX settings
    /// while Steam's Chromium UI (`steamwebhelper.exe`) stays sharp at 1.0× and capped at 30 FPS.
    @discardableResult
    public func writeDXMTConfig(
        inPrefix prefixName: String = "default",
        fpsCap: Int?,
        metalFXScale: Double?
    ) -> String? {
        let driveC = paths.prefixDirectory(named: prefixName).appendingPathComponent("drive_c", isDirectory: true)
        guard FileManager.default.fileExists(atPath: driveC.path) else { return nil }
        let confURL = driveC.appendingPathComponent("dxmt.conf", isDirectory: false)
        let content = RuntimeEnvironmentBuilder.renderDXMTConfig(fpsCap: fpsCap, metalFXScale: metalFXScale) + "\n"
        do {
            try content.write(to: confURL, atomically: true, encoding: .utf8)
            return #"C:\dxmt.conf"#
        } catch {
            return nil
        }
    }

    /// Launches the real Windows Steam Client asynchronously and returns its Process handle.
    @discardableResult
    public func launchSteam(
        inPrefix prefixName: String = "default",
        options: SteamLaunchOptions = SteamLaunchOptions()
    ) throws -> Process {
        let exeURL = steamExecutableURL(inPrefix: prefixName)
        guard FileManager.default.fileExists(atPath: exeURL.path) else {
            throw SteamError.steamNotInstalled(prefixName)
        }

        let activeManifest = (try? runner.loadManifest())?.resolved(for: options.wineEngine)
        let hasBundledDXMT = activeManifest?.hasBundledDXMT ?? false
        let steamRunning = isSteamProcessRunning()

        // Run Wine registry updates FIRST so any engine-switch `wineboot --update` finishes
        // before `installBackend` copies DXMT v0.81 DLLs into system32/syswow64.
        configureSteamWebHelperOverrides(
            inPrefix: prefixName,
            gameBackend: options.backend,
            wineEngine: options.wineEngine
        )

        if !steamRunning {
            if let activeManifest {
                try? PrefixManager(paths: paths, runner: runner).installBackend(
                    options.backend,
                    intoPrefix: paths.prefixDirectory(named: prefixName),
                    manifest: activeManifest
                )
            }
            configureSteamWebHelperWrapper(inPrefix: prefixName, enable: !hasBundledDXMT)
            cleanStaleSteamHTMLCacheLocks(inPrefix: prefixName)
            _ = syncAutoCompatToSteam(inPrefix: prefixName)
        }

        let dxmtConfigPath = (options.backend == .dxmt)
            ? writeDXMTConfig(inPrefix: prefixName, fpsCap: options.fpsCap, metalFXScale: options.metalFXScale)
            : nil

        var steamLaunchArgs = options.buildSteamArguments()
        if !hasBundledDXMT {
            if !steamLaunchArgs.contains("-cef-single-process") {
                steamLaunchArgs.append("-cef-single-process")
            }
            if !steamLaunchArgs.contains("-noverifyfiles") {
                steamLaunchArgs.append("-noverifyfiles")
            }
        }
        let wineArgs = [exeURL.path] + steamLaunchArgs

        var extraEnv: [String: String] = [
            "STEAM_DISABLE_BROWSER_SANDBOX": "1",
            "SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD": "1"
        ]
        if !hasBundledDXMT {
            extraEnv["WINEDLLOVERRIDES"] = "winemenubuilder.exe=d;winedbg.exe=d;gameoverlayrenderer,gameoverlayrenderer64=d"
        }

        let launchOptions = LaunchOptions(
            backend: options.backend,
            wineEngine: options.wineEngine,
            enableMetalHUD: options.enableMetalHUD,
            enableMsync: true,
            fpsCap: options.fpsCap,
            metalFXScale: options.metalFXScale,
            dxmtConfigFilePath: dxmtConfigPath,
            extraEnvironment: extraEnv
        )

        return try runner.spawnWine(
            prefixName: prefixName,
            arguments: wineArgs,
            options: launchOptions,
            workingDirectory: steamDirectoryURL(inPrefix: prefixName)
        )
    }

    /// Returns installed playable Steam games enriched with Auto-Compat reports and local Steam cover art.
    public func installedGameLibrary(inPrefix prefixName: String = "default") -> [SteamLibraryGame] {
        let steamDir = steamDirectoryURL(inPrefix: prefixName)
        let steamAppsDir = steamAppsURL(inPrefix: prefixName)
        let manifests = SteamManifestParser().scanSteamAppsDirectory(steamAppsDir)
        let detector = GameCompatibilityDetector()
        let hasD3DMetal = AlloyPlayPaths.detectLocalD3DMetalLibrary() != nil

        return manifests
            .filter { !GameCompatibilityDetector.redistAppIDs.contains($0.appID) }
            .map { manifest in
                let compat = detector.inspect(
                    manifest: manifest,
                    steamAppsURL: steamAppsDir,
                    hasLocalD3DMetal: hasD3DMetal
                )
                let artwork = detector.resolveArtwork(appID: manifest.appID, steamDirectoryURL: steamDir)
                return SteamLibraryGame(manifest: manifest, compat: compat, artwork: artwork)
            }
    }

    /// Writes auto-detected launch flags (e.g. `-dx11` for UE5) into `localconfig.vdf` for apps
    /// without existing custom `LaunchOptions`. Best called while Steam is not running.
    @discardableResult
    public func syncAutoCompatToSteam(inPrefix prefixName: String = "default") -> Int {
        let library = installedGameLibrary(inPrefix: prefixName)
        let reports = library.map(\.compat)
        return SteamLaunchOptionsSync().syncAutoLaunchOptions(
            inSteamDirectory: steamDirectoryURL(inPrefix: prefixName),
            reports: reports
        )
    }

    /// Checks whether a Steam client process (`steam.exe`) is currently active (zero-fork Darwin lookup).
    public func isSteamProcessRunning() -> Bool {
        SystemTelemetrySampler().isSteamRunningFast()
    }

    /// Launches a specific Steam game through `steam.exe -applaunch <appID>` with auto-detected
    /// compatibility flags (e.g. `-dx11`), per-game backend settings, and optional Metal Performance HUD.
    @discardableResult
    public func launchGame(
        appID: Int,
        inPrefix prefixName: String = "default",
        profile: GameLaunchProfile,
        compat: GameCompatibilityReport?,
        debugMode: Bool,
        steamMode: SteamMode = .desktop,
        wineEngine: WineEngine = .msync,
        fpsCap: Int? = nil,
        metalFXScale: Double? = nil
    ) throws -> GameLaunchResult {
        let exeURL = steamExecutableURL(inPrefix: prefixName)
        guard FileManager.default.fileExists(atPath: exeURL.path) else {
            throw SteamError.steamNotInstalled(prefixName)
        }

        let resolvedArgs = profile.resolvedLaunchArguments(compat: compat)
        let enableHUD = profile.resolvedMetalHUD(debugMode: debugMode)
        let steamAlreadyRunning = isSteamProcessRunning()
        let activeManifest = (try? runner.loadManifest())?.resolved(for: wineEngine)
        let hasBundledDXMT = activeManifest?.hasBundledDXMT ?? false

        if !steamAlreadyRunning {
            configureSteamWebHelperOverrides(
                inPrefix: prefixName,
                gameBackend: profile.backend,
                wineEngine: wineEngine
            )
            if let activeManifest {
                try? PrefixManager(paths: paths, runner: runner).installBackend(
                    profile.backend,
                    intoPrefix: paths.prefixDirectory(named: prefixName),
                    manifest: activeManifest
                )
            }
            configureSteamWebHelperWrapper(inPrefix: prefixName, enable: !hasBundledDXMT)
            cleanStaleSteamHTMLCacheLocks(inPrefix: prefixName)
            _ = syncAutoCompatToSteam(inPrefix: prefixName)
        }

        var steamArgs: [String] = []
        if !steamAlreadyRunning {
            if steamMode == .bigPicture {
                steamArgs.append(contentsOf: ["-gamepadui", "-no-cef-sandbox"])
            } else {
                steamArgs.append("-no-cef-sandbox")
            }
            if !hasBundledDXMT {
                steamArgs.append(contentsOf: ["-cef-single-process", "-noverifyfiles"])
            }
        }
        steamArgs.append("-applaunch")
        steamArgs.append(String(appID))
        steamArgs.append(contentsOf: resolvedArgs)

        let dxmtConfigPath = (profile.backend == .dxmt)
            ? writeDXMTConfig(inPrefix: prefixName, fpsCap: fpsCap, metalFXScale: metalFXScale)
            : nil

        var extraEnv: [String: String] = [
            "STEAM_DISABLE_BROWSER_SANDBOX": "1",
            "SDL_GAMECONTROLLER_ALLOW_STEAM_VIRTUAL_GAMEPAD": "1"
        ]
        if !hasBundledDXMT {
            extraEnv["WINEDLLOVERRIDES"] = "winemenubuilder.exe=d;winedbg.exe=d;gameoverlayrenderer,gameoverlayrenderer64=d"
        }

        let launchOptions = LaunchOptions(
            backend: profile.backend,
            wineEngine: wineEngine,
            enableMetalHUD: enableHUD,
            enableMsync: true,
            fpsCap: fpsCap,
            metalFXScale: metalFXScale,
            dxmtConfigFilePath: dxmtConfigPath,
            extraEnvironment: extraEnv
        )

        let process = try runner.spawnWine(
            prefixName: prefixName,
            arguments: [exeURL.path] + steamArgs,
            options: launchOptions,
            workingDirectory: steamDirectoryURL(inPrefix: prefixName)
        )

        return GameLaunchResult(
            appID: appID,
            process: process,
            appliedArguments: resolvedArgs,
            backend: profile.backend,
            metalHUDEnabled: enableHUD
        )
    }

    /// Silently installs Steamworks `_CommonRedist` packages (DirectX Jun2010, VC++ 2010, PhysX)
    /// into the prefix if they exist on disk and native `d3dcompiler_43.dll` is not yet installed.
    @discardableResult
    public func installCommonRedistIfNeeded(
        inPrefix prefixName: String = "default",
        force: Bool = false
    ) -> [String] {
        let fm = FileManager.default
        let prefixDir = paths.prefixDirectory(named: prefixName)
        let syswow64D3DCompiler = prefixDir.appendingPathComponent("drive_c/windows/syswow64/d3dcompiler_43.dll")
        let d3dSize = (try? syswow64D3DCompiler.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let needsDirectX = force || d3dSize < 500_000

        let commonRedistDir = steamAppsURL(inPrefix: prefixName)
            .appendingPathComponent("common/Steamworks Shared/_CommonRedist", isDirectory: true)
        guard fm.fileExists(atPath: commonRedistDir.path) else {
            return []
        }

        var installed: [String] = []
        let opts = LaunchOptions(backend: .wined3d)

        if needsDirectX {
            let dxSetup = commonRedistDir.appendingPathComponent("DirectX/Jun2010/DXSETUP.exe")
            if fm.fileExists(atPath: dxSetup.path) {
                if let res = try? runner.runWine(prefixName: prefixName, arguments: [dxSetup.path, "/silent"], options: opts, captureOutput: true),
                   res.exitCode == 0 {
                    installed.append("DirectX Jun2010")
                    for dll in ["d3dcompiler_43", "d3dcompiler_47", "d3dx11_43", "d3dx10_43", "d3dx9_43"] {
                        _ = try? runner.runWine(
                            prefixName: prefixName,
                            arguments: ["reg", "add", #"HKCU\Software\Wine\DllOverrides"#, "/v", dll, "/t", "REG_SZ", "/d", "native,builtin", "/f"],
                            options: opts,
                            captureOutput: true
                        )
                    }
                }
            }
        }

        let vc2010x86 = commonRedistDir.appendingPathComponent("vcredist/2010/vcredist_x86.exe")
        let msvcr100 = prefixDir.appendingPathComponent("drive_c/windows/syswow64/msvcr100.dll")
        let msvcrSize = (try? msvcr100.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if (force || msvcrSize < 500_000), fm.fileExists(atPath: vc2010x86.path) {
            if let res = try? runner.runWine(prefixName: prefixName, arguments: [vc2010x86.path, "/q", "/norestart"], options: opts, captureOutput: true),
               res.exitCode == 0 {
                installed.append("VC++ 2010 x86")
                for dll in ["msvcr100", "msvcp100"] {
                    _ = try? runner.runWine(
                        prefixName: prefixName,
                        arguments: ["reg", "add", #"HKCU\Software\Wine\DllOverrides"#, "/v", dll, "/t", "REG_SZ", "/d", "native,builtin", "/f"],
                        options: opts,
                        captureOutput: true
                    )
                }
            }
        }

        return installed
    }

    /// Terminates active Wine game processes without killing Steam itself.
    @discardableResult
    public func forceKillActiveGames() -> [String] {
        let games = SystemTelemetrySampler().sample().activeWineGames
        var killed: [String] = []
        for proc in games {
            if kill(proc.pid, SIGTERM) == 0 {
                killed.append(proc.name)
            }
        }
        return killed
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
