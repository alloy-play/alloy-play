import Foundation
import AlloyPlayCore

@main
struct AlloyPlayCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        do {
            try await run(arguments: args)
        } catch {
            fputs("Error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func run(arguments: [String]) async throws {
        guard let command = arguments.first else {
            printUsage()
            return
        }

        let paths = AlloyPlayPaths()
        let bootstrapper = RuntimeBootstrapper(paths: paths)
        let runner = WineProcessRunner(paths: paths)
        let prefixManager = PrefixManager(paths: paths, runner: runner)
        let steamManager = SteamManager(paths: paths, runner: runner)

        switch command {
        case "steam":
            try await handleSteam(Array(arguments.dropFirst()), steamManager: steamManager)

        case "compat":
            let prefixName = parseOption("--prefix", in: Array(arguments.dropFirst())) ?? "default"
            let games = steamManager.installedGameLibrary(inPrefix: prefixName)
            if games.isEmpty {
                print("No playable Steam games found in prefix '\(prefixName)'.")
            } else {
                for g in games {
                    let flags = g.compat.autoLaunchArguments.isEmpty ? "(none)" : g.compat.autoLaunchArguments.joined(separator: " ")
                    print("[\(g.manifest.appID)] \(g.manifest.name)")
                    print("  Engine: \(g.compat.engine.rawValue) | Arch: \(g.compat.architecture.rawValue) | Rating: \(g.compat.rating.rawValue)")
                    print("  Backend: \(g.compat.recommendedBackend.rawValue.uppercased()) | Auto Flags: \(flags)")
                    if let note = g.compat.notes.first {
                        print("  Note: \(note)")
                    }
                }
            }

        case "telemetry":
            let sampler = SystemTelemetrySampler()
            _ = sampler.sample()
            try? await Task.sleep(for: .milliseconds(350))
            let snap = sampler.sample()
            let tempText = snap.socTemperatureCelsius.map { String(format: "%.1f °C", $0) } ?? "N/A"
            let peakText = snap.peakTemperatureCelsius.map { String(format: "%.1f °C", $0) } ?? "N/A"
            print("AlloyPlay System Telemetry")
            print("--------------------------")
            print("SoC Temp:     \(tempText) (Peak: \(peakText), Thermal: \(snap.thermalState.rawValue))")
            print(String(format: "CPU Usage:    %.1f%%", snap.cpuUsagePercent))
            print(String(format: "Memory:       %.2f / %.0f GB", snap.memoryUsedGB, snap.memoryTotalGB))
            print("Steam Active: \(snap.isSteamRunning ? "yes" : "no")")
            if snap.activeWineGames.isEmpty {
                print("Active Games: (none)")
            } else {
                for g in snap.activeWineGames {
                    print(String(format: "Active Game:  %@ (PID %d, CPU %.1f%%, RAM %.0f MB)", g.name, g.pid, g.cpuPercent, g.memoryMB))
                }
            }

        case "debug":
            let sub = arguments.dropFirst().first ?? "status"
            let store = GameProfileStore(paths: paths)
            var settings = store.loadSettings()
            switch sub {
            case "on", "true", "1":
                settings.debugMode = true
                try store.saveSettings(settings)
                print("Debug Mode enabled (Floating Telemetry HUD + Metal FPS HUD).")
            case "off", "false", "0":
                settings.debugMode = false
                try store.saveSettings(settings)
                print("Debug Mode disabled.")
            default:
                print("Debug Mode: \(settings.debugMode ? "ON" : "OFF") (Corner: \(settings.hudCorner.rawValue))")
            }

        case "catalog":
            let resolution = await RuntimeCatalogClient().resolveCatalog()
            switch resolution.source {
            case .remoteCDN(let url):
                print("Catalog Source: Remote CDN (\(url.absoluteString))")
            case .builtInFallback(let reason):
                print("Catalog Source: Built-in upstream CDN (\(reason))")
            }
            print("Channel:        \(resolution.catalog.channel)")
            print("Wine:           \(resolution.catalog.components.wine.version) -> \(resolution.catalog.components.wine.url.absoluteString)")
            if let msync = resolution.catalog.components.wineMSync {
                print("Wine MSync:     \(msync.version) -> \(msync.url.absoluteString)")
            }
            print("DXMT:           \(resolution.catalog.components.dxmt.version) -> \(resolution.catalog.components.dxmt.url.absoluteString)")
            if let dxvk = resolution.catalog.components.dxvk {
                print("DXVK:           \(dxvk.version) -> \(dxvk.url.absoluteString)")
            }
            if let mvk = resolution.catalog.components.moltenvk {
                print("MoltenVK:       \(mvk.version) -> \(mvk.url.absoluteString)")
            }
            if let steam = resolution.catalog.components.steamInstaller {
                print("SteamSetup:     \(steam.version) -> \(steam.url.absoluteString)")
            }

        case "bootstrap":
            let rest = Array(arguments.dropFirst())
            let options = BootstrapOptions(
                forceRedownload: rest.contains("--force"),
                includeDXVK: !rest.contains("--skip-dxvk"),
                includeMoltenVK: !rest.contains("--skip-moltenvk"),
                initializeDefaultPrefix: !rest.contains("--no-prefix")
            )
            let result = try await bootstrapper.ensureReady(options: options) { progress in
                let pct = Int((progress.fractionCompleted * 100).rounded())
                print("[\(String(format: "%3d", pct))%] \(progress.message)")
            }
            let fetched = result.downloadedComponents.isEmpty ? "none (all cached)" : result.downloadedComponents.joined(separator: ", ")
            print("Ready! Wine \(result.manifest.wineVersion), DXMT \(result.manifest.dxmtVersion) | fetched: \(fetched)")

        case "doctor":
            let report = EnvironmentDoctor(paths: paths).run()
            print("AlloyPlay Environment Doctor")
            print("----------------------------")
            for check in report.checks {
                let icon = check.passed ? "[OK]" : "[!!]"
                print("\(icon) \(check.name): \(check.detail)")
            }
            if !report.isHealthy {
                exit(1)
            }

        case "status":
            let manifest = try runner.loadManifest()
            print("Runtime Home: \(paths.baseDirectory.path)")
            print("Wine:         \(manifest.wineVersion) (\(manifest.wineBinaryPath))")
            if let msyncVer = manifest.wineMSyncVersion, let msyncBin = manifest.wineMSyncBinaryPath {
                print("Wine MSync:   \(msyncVer) (\(msyncBin))")
            }
            print("DXMT:         \(manifest.dxmtVersion)")
            print("DXVK:         \(manifest.dxvkVersion ?? "not installed")")
            print("MoltenVK:     \(manifest.moltenVKVersion ?? "not installed")")
            let prefixes = prefixManager.listPrefixes()
            print("Prefixes:     \(prefixes.isEmpty ? "(none)" : prefixes.joined(separator: ", "))")

        case "prefix":
            try await handlePrefix(Array(arguments.dropFirst()), bootstrapper: bootstrapper, manager: prefixManager, paths: paths)

        case "run":
            try await handleRun(Array(arguments.dropFirst()), bootstrapper: bootstrapper, runner: runner, paths: paths)

        case "kill":
            let prefixName = parseOption("--prefix", in: Array(arguments.dropFirst())) ?? "default"
            let result = try runner.killPrefix(prefixName: prefixName)
            print("Sent wineserver -k to prefix '\(prefixName)' (exit \(result.exitCode)).")

        case "-h", "--help", "help":
            printUsage()

        default:
            fputs("Unknown command: \(command)\n", stderr)
            printUsage()
            exit(2)
        }
    }

    static func handleSteam(_ args: [String], steamManager: SteamManager) async throws {
        guard let sub = args.first else {
            print("Usage: alloyplay steam <status|install|launch|games> [--prefix name] [--backend dxmt|dxvk|d3dmetal|wined3d] [--hud] [--desktop] [--gpu-cef]")
            return
        }
        let rest = Array(args.dropFirst())
        let prefixName = parseOption("--prefix", in: rest) ?? "default"

        switch sub {
        case "status":
            let st = steamManager.status(inPrefix: prefixName)
            print("Steam Prefix:     \(st.prefixName)")
            print("Installed:        \(st.isInstalled ? "yes" : "no")")
            print("Executable:       \(st.executablePath)")
            print("Installed Games:  \(st.installedGames.count)")

        case "install":
            let force = rest.contains("--force")
            let st = try await steamManager.installSteam(inPrefix: prefixName, forceReinstall: force) { progress in
                let pct = Int((progress.fractionCompleted * 100).rounded())
                print("[\(String(format: "%3d", pct))%] \(progress.message)")
                fflush(stdout)
            }
            print("Steam ready at \(st.executablePath)")

        case "launch":
            let store = GameProfileStore()
            let saved = store.loadSettings()
            let backendRaw = parseOption("--backend", in: rest) ?? saved.defaultBackend.rawValue
            guard let backend = GraphicsBackend(rawValue: backendRaw) else {
                fputs("Invalid backend '\(backendRaw)'. Choose: dxmt, dxvk, d3dmetal, wined3d\n", stderr)
                exit(2)
            }
            let useBigPicture: Bool
            if rest.contains("--big-picture") || rest.contains("--gamepadui") {
                useBigPicture = true
            } else if rest.contains("--desktop") {
                useBigPicture = false
            } else {
                useBigPicture = saved.steamMode == .bigPicture
            }
            let disableCEFGPU = rest.contains("--no-gpu-cef")
            let metalFXScale: Double?
            if let fxRaw = parseOption("--metalfx", in: rest)?.lowercased() {
                if fxRaw == "off" || fxRaw == "0" {
                    metalFXScale = nil
                } else if let factor = Double(fxRaw), factor > 1.0 {
                    metalFXScale = factor
                } else {
                    metalFXScale = MetalFXMode.quality.upscaleFactor
                }
            } else {
                metalFXScale = saved.metalFX.upscaleFactor
            }
            let fpsCap: Int?
            if let capRaw = parseOption("--fps-cap", in: rest), let parsed = Int(capRaw) {
                fpsCap = parsed > 0 ? parsed : nil
            } else {
                fpsCap = saved.fpsCap.optionalValue
            }
            let engineRaw = parseOption("--engine", in: rest)?.lowercased() ?? saved.wineEngine.rawValue
            let wineEngine = WineEngine(rawValue: engineRaw) ?? saved.wineEngine
            let options = SteamLaunchOptions(
                gamepadUI: useBigPicture,
                disableCEFSandbox: true,
                disableCEFGPU: disableCEFGPU,
                backend: backend,
                wineEngine: wineEngine,
                enableMetalHUD: rest.contains("--hud") || saved.effectiveMetalHUD,
                fpsCap: fpsCap,
                metalFXScale: metalFXScale
            )
            if !steamManager.isSteamInstalled(inPrefix: prefixName) {
                print("Steam is not installed in prefix '\(prefixName)' — installing automatically from Valve CDN...")
                _ = try await steamManager.installSteam(inPrefix: prefixName) { progress in
                    let pct = Int((progress.fractionCompleted * 100).rounded())
                    print("[\(String(format: "%3d", pct))%] \(progress.message)")
                    fflush(stdout)
                }
            }
            let process = try steamManager.launchSteam(inPrefix: prefixName, options: options)
            let fxDesc = metalFXScale.map { String(format: "%.1fx", $0) } ?? "off"
            print("Launched Steam (PID \(process.processIdentifier)) | engine: \(wineEngine.rawValue) | backend: \(backend.rawValue) | metalFX: \(fxDesc) | args: \(options.buildSteamArguments().joined(separator: " "))")
            if rest.contains("--wait") {
                process.waitUntilExit()
            }

        case "games":
            let st = steamManager.status(inPrefix: prefixName)
            if st.installedGames.isEmpty {
                print("No Steam games found in \(st.steamAppsPath)")
            } else {
                for game in st.installedGames {
                    print("- [\(game.appID)] \(game.name) (\(game.installDir))")
                }
            }

        case "launch-game":
            guard let appIDStr = positionalArgs(from: rest, optionsWithValues: ["--prefix", "--backend"]).first,
                  let appID = Int(appIDStr) else {
                fputs("Usage: alloyplay steam launch-game <appID> [--prefix name] [--debug]\n", stderr)
                exit(2)
            }
            let library = steamManager.installedGameLibrary(inPrefix: prefixName)
            let match = library.first { $0.manifest.appID == appID }
            let store = GameProfileStore()
            let settings = store.loadSettings()
            let debugMode = rest.contains("--debug") || settings.debugMode
            let profile = store.profile(for: appID, compat: match?.compat)
            let result = try steamManager.launchGame(
                appID: appID,
                inPrefix: prefixName,
                profile: profile,
                compat: match?.compat,
                debugMode: debugMode,
                steamMode: settings.steamMode,
                wineEngine: settings.wineEngine,
                fpsCap: settings.fpsCap.optionalValue,
                metalFXScale: settings.metalFX.upscaleFactor
            )
            let flags = result.appliedArguments.isEmpty ? "(none)" : result.appliedArguments.joined(separator: " ")
            print("Launched AppID \(appID) via \(result.backend.rawValue.uppercased()) | flags: \(flags) | Metal HUD: \(result.metalHUDEnabled ? "ON" : "OFF")")

        default:
            fputs("Unknown steam subcommand: \(sub)\n", stderr)
            exit(2)
        }
    }

    static func handlePrefix(
        _ args: [String],
        bootstrapper: RuntimeBootstrapper,
        manager: PrefixManager,
        paths: AlloyPlayPaths
    ) async throws {
        guard let sub = args.first else {
            print("Usage: alloyplay prefix <init|list> [name] [--backend dxmt|dxvk|d3dmetal|wined3d]")
            return
        }
        switch sub {
        case "list":
            let prefixes = manager.listPrefixes()
            if prefixes.isEmpty {
                print("No prefixes initialized yet.")
            } else {
                for name in prefixes {
                    print("- \(name)")
                }
            }
        case "init":
            if !FileManager.default.fileExists(atPath: paths.manifestURL.path) {
                print("Runtime not present locally — fetching automatically from CDN...")
                _ = try await bootstrapper.ensureReady(options: BootstrapOptions(initializeDefaultPrefix: false)) { p in
                    let pct = Int((p.fractionCompleted * 100).rounded())
                    print("[\(String(format: "%3d", pct))%] \(p.message)")
                }
            }
            let rest = Array(args.dropFirst())
            let backendRaw = parseOption("--backend", in: rest) ?? "dxmt"
            guard let backend = GraphicsBackend(rawValue: backendRaw) else {
                fputs("Invalid backend '\(backendRaw)'. Choose: dxmt, dxvk, d3dmetal, wined3d\n", stderr)
                exit(2)
            }
            let name = positionalArgs(from: rest, optionsWithValues: ["--backend"]).first ?? "default"
            print("Initializing prefix '\(name)' with backend '\(backend.rawValue)'...")
            let metadata = try manager.initializePrefix(name: name, backend: backend)
            print("Prefix '\(metadata.name)' ready (Wine \(metadata.wineVersion), backend \(metadata.defaultBackend.rawValue)).")
        default:
            fputs("Unknown prefix subcommand: \(sub)\n", stderr)
            exit(2)
        }
    }

    static func handleRun(
        _ args: [String],
        bootstrapper: RuntimeBootstrapper,
        runner: WineProcessRunner,
        paths: AlloyPlayPaths
    ) async throws {
        if !FileManager.default.fileExists(atPath: paths.manifestURL.path) {
            print("Runtime not present locally — fetching automatically from CDN...")
            _ = try await bootstrapper.ensureReady(options: BootstrapOptions(initializeDefaultPrefix: true)) { p in
                let pct = Int((p.fractionCompleted * 100).rounded())
                print("[\(String(format: "%3d", pct))%] \(p.message)")
            }
        }

        let prefixName = parseOption("--prefix", in: args) ?? "default"
        let backendRaw = parseOption("--backend", in: args) ?? "dxmt"
        guard let backend = GraphicsBackend(rawValue: backendRaw) else {
            fputs("Invalid backend '\(backendRaw)'. Choose: dxmt, dxvk, d3dmetal, wined3d\n", stderr)
            exit(2)
        }
        let enableHUD = args.contains("--hud")
        let wineArgs = extractRunTarget(from: args)
        guard !wineArgs.isEmpty else {
            fputs("Usage: alloyplay run [--prefix name] [--backend dxmt|dxvk|d3dmetal|wined3d] [--hud] [--] <exe> [args...]\n", stderr)
            exit(2)
        }

        let options = LaunchOptions(backend: backend, enableMetalHUD: enableHUD)
        let result = try runner.runWine(
            prefixName: prefixName,
            arguments: wineArgs,
            options: options,
            captureOutput: false
        )
        if result.exitCode != 0 {
            exit(result.exitCode)
        }
    }

    private static func parseOption(_ flag: String, in args: [String]) -> String? {
        guard let index = args.firstIndex(of: flag), index + 1 < args.count else {
            return nil
        }
        return args[index + 1]
    }

    private static func positionalArgs(from args: [String], optionsWithValues: Set<String>) -> [String] {
        var result: [String] = []
        var i = 0
        while i < args.count {
            let token = args[i]
            if optionsWithValues.contains(token) {
                i += 2
                continue
            }
            if token.hasPrefix("-") {
                i += 1
                continue
            }
            result.append(token)
            i += 1
        }
        return result
    }

    private static func extractRunTarget(from args: [String]) -> [String] {
        if let separator = args.firstIndex(of: "--") {
            return Array(args.suffix(from: separator + 1))
        }
        let optionsWithValues: Set<String> = ["--prefix", "--backend"]
        let flags: Set<String> = ["--hud"]
        var i = 0
        while i < args.count {
            let token = args[i]
            if optionsWithValues.contains(token) {
                i += 2
                continue
            }
            if flags.contains(token) {
                i += 1
                continue
            }
            return Array(args.suffix(from: i))
        }
        return []
    }

    static func printUsage() {
        print("""
        AlloyPlay CLI (Milestone 3 — Gaming Mode, Auto-Compat & Debug Telemetry)

        Commands:
          catalog                                   Show resolved CDN runtime catalog URLs
          bootstrap [--force] [--skip-dxvk] [--skip-moltenvk] [--no-prefix]
                                                    Auto-fetch Wine/DXMT/DXVK/MoltenVK from CDN & init prefix
          compat [--prefix name]                    Inspect installed games with Auto-Compat engine/arch/flag detection
          telemetry                                 Print live Apple Silicon temperature, CPU, RAM & active Wine games
          debug <on|off|status>                     Toggle persisted Debug Mode flag (corner HUD + Metal FPS HUD)
          steam status [--prefix name]              Show Steam installation status & game count
          steam install [--prefix name] [--force]   Fetch SteamSetup.exe from Valve CDN & install silently
          steam launch [--prefix name] [--backend <backend>] [--hud] [--desktop|--big-picture] [--metalfx off|1.5|2.0] [--fps-cap N] [--wait]
                                                    Launch Windows Steam Client (lightweight Desktop + MetalFX by default)
          steam launch-game <appID> [--prefix name] [--debug]
                                                    Launch a Steam game with Auto-Compat flags & Metal HUD
          steam games [--prefix name]               List installed Steam games parsed from .acf manifests
          doctor                                    Check Rosetta 2, Wine, DXMT, and prefix health
          status                                    Show installed runtime versions and prefixes
          prefix list                               List initialized Wine prefixes
          prefix init [name] [--backend <backend>]  Create prefix and install graphics backend (default: dxmt)
          run [--prefix name] [--backend <backend>] [--hud] [--] <exe> [args...]
                                                    Execute a Windows binary through Wine + Metal (auto-fetches runtime if missing)
          kill [--prefix name]                      Stop all Wine processes in a prefix
        """)
    }
}
