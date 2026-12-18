#if STANDALONE_TEST_RUNNER
import Foundation
import AlloyPlayCore

@main
@MainActor
struct StandaloneTestRunner {
    static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            print("  [PASS] \(message)")
        } else {
            fputs("  [FAIL] \(message)\n", stderr)
            failures += 1
        }
    }

    static func main() {
        print("Running AlloyPlayCore verification suite...")

        // 1. DXMT + Metal HUD env
        let manifest = RuntimeManifest(
            installedAt: "2026-12-17T00:00:00Z",
            wineVersion: "staging-11.23",
            dxmtVersion: "v0.81",
            wineBinaryPath: "/tmp/runtime/wine/bin/wine",
            wineserverBinaryPath: "/tmp/runtime/wine/bin/wineserver",
            dxmtRootPath: "/tmp/runtime/dxmt"
        )
        let dxmtEnv = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true),
            options: LaunchOptions(backend: .dxmt, enableMetalHUD: true, enableMsync: true),
            baseEnvironment: ["PATH": "/usr/bin:/bin"]
        )
        expect(dxmtEnv["WINEPREFIX"] == "/tmp/prefixes/default", "WINEPREFIX is set")
        expect(dxmtEnv["WINEARCH"] == "win64", "WINEARCH is win64")
        expect(dxmtEnv["WINEMSYNC"] == "1" && dxmtEnv["WINEESYNC"] == nil, "WINEMSYNC enabled without WINEESYNC")
        expect(dxmtEnv["MTL_HUD_ENABLED"] == "1", "MTL_HUD_ENABLED enabled")
        expect(dxmtEnv["WINEDLLOVERRIDES"]?.contains("d3d11=n") == true, "DXMT overrides d3d11=n")
        expect(dxmtEnv["WINEDLLOVERRIDES"]?.contains("winemetal=b") == true, "DXMT loads winemetal=b as builtin")
        expect(dxmtEnv["DXMT_ALLOW_CROSS_PROCESS_SWAPCHAIN"] == "1", "DXMT cross-process swapchain enabled")

        // 2. DXVK + MoltenVK env
        let dxvkEnv = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/dxvk", isDirectory: true),
            options: LaunchOptions(backend: .dxvk, enableMetalHUD: false, enableEsync: true, enableMsync: false),
            baseEnvironment: [:],
            moltenVKICDPath: "/tmp/runtime/moltenvk/MoltenVK_icd.json"
        )
        expect(dxvkEnv["DXVK_ASYNC"] == "1", "DXVK_ASYNC enabled")
        expect(dxvkEnv["WINEESYNC"] == "1", "WINEESYNC enabled")
        expect(dxvkEnv["VK_ICD_FILENAMES"] == "/tmp/runtime/moltenvk/MoltenVK_icd.json", "VK_ICD_FILENAMES configured")

        // 3. Steam .acf parser
        let acf = """
        "AppState"
        {
            "appid"        "1145360"
            "name"         "Hades"
            "installdir"   "Hades"
            "SizeOnDisk"   "11223344556"
            "UserConfig"
            {
                "language" "english"
            }
        }
        """
        let parsed = SteamManifestParser().parse(contents: acf)
        expect(
            parsed == SteamAppManifest(appID: 1145360, name: "Hades", installDir: "Hades", sizeOnDisk: 11_223_344_556),
            "SteamManifestParser parses appmanifest_*.acf"
        )

        // 4. Paths override
        let paths = AlloyPlayPaths(environment: ["ALLOYPLAY_HOME": "/tmp/custom-alloyplay"])
        expect(paths.manifestURL.path == "/tmp/custom-alloyplay/runtime/manifest.json", "ALLOYPLAY_HOME override works")

        // 5. CDN catalog JSON decode & mirrors
        let catalogJSON = """
        {
          "schemaVersion": 1,
          "channel": "staging",
          "updatedAt": "2026-12-17T00:00:00Z",
          "components": {
            "wine": {
              "version": "staging-11.23",
              "url": "https://cdn.example.com/wine.tar.xz",
              "mirrors": ["https://mirror.example.com/wine.tar.xz"],
              "archiveFormat": "tar.xz"
            },
            "dxmt": {
              "version": "v0.81",
              "url": "https://cdn.example.com/dxmt.tar.gz",
              "mirrors": [],
              "archiveFormat": "tar.gz"
            }
          }
        }
        """
        let decoded = try? JSONDecoder().decode(RuntimeCatalog.self, from: Data(catalogJSON.utf8))
        expect(decoded?.components.wine.candidateURLs.count == 2, "CDN catalog decodes primary + mirror URLs")
        expect(RuntimeCatalog.builtInDefault.components.steamInstaller?.candidateURLs.count == 2, "Built-in catalog has Steam CDN + mirror")

        // 6. SHA-256 verification helper
        let tmpFile = FileManager.default.temporaryDirectory.appendingPathComponent("alloyplay-sha-\(UUID().uuidString)")
        try? Data("alloyplay".utf8).write(to: tmpFile)
        defer { try? FileManager.default.removeItem(at: tmpFile) }
        let okHash = (try? RuntimeBootstrapper.verifySHA256(of: tmpFile, expectedHex: "4ba8e40951b014edb6228bfe7654be3ee81f61c5fed08804bae76e9f87e10d3d")) == true
        let badHash = (try? RuntimeBootstrapper.verifySHA256(of: tmpFile, expectedHex: "deadbeef")) == false
        expect(okHash && badHash, "RuntimeBootstrapper.verifySHA256 validates digests accurately")

        // 7. SteamLaunchOptions & SteamManager path resolution
        let steamDefaults = SteamLaunchOptions()
        expect(
            steamDefaults.buildSteamArguments() == ["-no-cef-sandbox"],
            "SteamLaunchOptions defaults to Desktop mode without -cef-disable-gpu (-no-cef-sandbox)"
        )
        let steamBigPicture = SteamLaunchOptions(gamepadUI: true, disableCEFSandbox: true, disableCEFGPU: false)
        expect(
            steamBigPicture.buildSteamArguments() == ["-gamepadui", "-no-cef-sandbox"],
            "SteamLaunchOptions supports optional Big Picture mode (-gamepadui)"
        )
        let steamManager = SteamManager(paths: AlloyPlayPaths(environment: ["ALLOYPLAY_HOME": "/tmp/alloyplay-steam"]))
        expect(
            steamManager.steamExecutableURL(inPrefix: "default").path.hasSuffix("drive_c/Program Files (x86)/Steam/steam.exe"),
            "SteamManager resolves drive_c/Program Files (x86)/Steam/steam.exe"
        )

        // 8. Auto-Compat PE architecture & UE5 -dx11 detection
        let fakeSteamApps = FileManager.default.temporaryDirectory.appendingPathComponent("alloyplay-compat-\(UUID().uuidString)", isDirectory: true)
        let ue5GameDir = fakeSteamApps.appendingPathComponent("common/TestUE5Game", isDirectory: true)
        let ue5Win64 = ue5GameDir.appendingPathComponent("Game/Binaries/Win64", isDirectory: true)
        let ue5D3D12 = ue5Win64.appendingPathComponent("D3D12", isDirectory: true)
        let ue5EngineBin = ue5GameDir.appendingPathComponent("Engine/Binaries", isDirectory: true)
        try? FileManager.default.createDirectory(at: ue5D3D12, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: ue5EngineBin, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fakeSteamApps) }

        var pe64 = Data(repeating: 0, count: 128)
        pe64[0] = 0x4D; pe64[1] = 0x5A // MZ
        pe64[60] = 0x40 // e_lfanew = 64
        pe64[64] = 0x50; pe64[65] = 0x45 // PE\0\0
        pe64[68] = 0x64; pe64[69] = 0x86 // IMAGE_FILE_MACHINE_AMD64
        let shippingExe = ue5Win64.appendingPathComponent("Game-Win64-Shipping.exe")
        try? pe64.write(to: shippingExe)

        let ue5Manifest = SteamAppManifest(appID: 999999, name: "Test UE5 Game", installDir: "TestUE5Game")
        let ue5Report = GameCompatibilityDetector().inspect(manifest: ue5Manifest, steamAppsURL: fakeSteamApps, hasLocalD3DMetal: false)
        expect(ue5Report.engine == .unreal5, "Auto-Compat detects Unreal Engine 5")
        expect(ue5Report.architecture == .x64, "PE header parser detects 64-bit x64 executable")
        expect(ue5Report.autoLaunchArguments.contains("-dx11"), "Auto-Compat auto-adds -dx11 for UE5 DX12 without D3DMetal")

        // 9. Steam localconfig.vdf LaunchOptions injector
        let sampleVDF = """
        "UserLocalConfigStore"
        {
        \t"Software"
        \t{
        \t\t"Valve"
        \t\t{
        \t\t\t"Steam"
        \t\t\t{
        \t\t\t\t"apps"
        \t\t\t\t{
        \t\t\t\t\t"4704690"
        \t\t\t\t\t{
        \t\t\t\t\t\t"LastPlayed"\t\t"1797480670"
        \t\t\t\t\t}
        \t\t\t\t}
        \t\t\t}
        \t\t}
        \t}
        }
        """
        let injectedVDF = SteamLaunchOptionsSync.injectLaunchOptionsIfMissing(inVDF: sampleVDF, appID: 4704690, launchOptions: "-dx11")
        expect(injectedVDF?.contains("\"LaunchOptions\"\t\t\"-dx11\"") == true, "SteamLaunchOptionsSync injects -dx11 when missing")
        let skippedAgain = injectedVDF.flatMap { SteamLaunchOptionsSync.injectLaunchOptionsIfMissing(inVDF: $0, appID: 4704690, launchOptions: "-dx12") }
        expect(skippedAgain == nil, "SteamLaunchOptionsSync does not overwrite existing LaunchOptions")

        // 10. Debug Mode flag + GameProfileStore persistence
        expect(AlloyPlaySettings.environmentRequestsDebugMode(["ALLOYPLAY_DEBUG": "1"]) == true, "ALLOYPLAY_DEBUG=1 activates debug mode")
        let profile = GameLaunchProfile(appID: 999999, backend: .dxmt, forceDX11Override: nil, enableMetalHUDOverride: nil, customLaunchArgs: "-windowed")
        expect(profile.resolvedLaunchArguments(compat: ue5Report) == ["-dx11", "-windowed"], "GameLaunchProfile merges auto -dx11 + custom args")
        expect(profile.resolvedMetalHUD(debugMode: true) == true, "Debug mode enables Metal Performance HUD by default")

        // 11. Wine process telemetry parser
        let samplePS = """
        99190 3.2 120000 C:\\Program Files (x86)\\Steam\\steam.exe -gamepadui
        99388 1.5 90000 C:\\Program Files (x86)\\Steam\\bin\\cef\\cef.win64\\steamwebhelper.exe
        91900 180.5 650000 C:\\Program Files (x86)\\Steam\\steamapps\\common\\MECCHA CHAMELEON\\Chameleon\\Binaries\\Win64\\PenguinHotel-Win64-Shipping.exe -dx11
        """
        let parsedProcs = SystemTelemetrySampler.parseWineProcessList(samplePS)
        expect(parsedProcs.steamRunning == true, "Telemetry parser detects running steam.exe")
        expect(parsedProcs.games.first?.name == "PenguinHotel-Win64-Shipping.exe", "Telemetry parser isolates active Windows game process")

        // 12. FPS Cap, MetalFX & Appearance/Language/SteamMode defaults
        let cappedEnv = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true),
            options: LaunchOptions(backend: .dxmt, enableMetalHUD: false, enableMsync: true, fpsCap: 60),
            baseEnvironment: [:]
        )
        expect(cappedEnv["DXMT_CONFIG"] == "d3d11.preferredMaxFrameRate=60", "FPS cap sets DXMT_CONFIG preferredMaxFrameRate=60")
        expect(cappedEnv["DXMT_METALFX_SPATIAL_SWAPCHAIN"] == nil, "MetalFX disabled when metalFXScale is nil")

        let metalFXEnv = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true),
            options: LaunchOptions(backend: .dxmt, enableMetalHUD: false, enableMsync: true, fpsCap: nil, metalFXScale: 1.5),
            baseEnvironment: [:]
        )
        expect(metalFXEnv["DXMT_METALFX_SPATIAL_SWAPCHAIN"] == "1", "MetalFX enables DXMT_METALFX_SPATIAL_SWAPCHAIN=1")
        expect(
            metalFXEnv["DXMT_CONFIG"] == "d3d11.preferredMaxFrameRate=0;d3d11.metalSpatialUpscaleFactor=1.5",
            "MetalFX sets uncapped FPS + metalSpatialUpscaleFactor=1.5 in DXMT_CONFIG"
        )

        let confFileEnv = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true),
            options: LaunchOptions(backend: .dxmt, fpsCap: nil, metalFXScale: 1.33, dxmtConfigFilePath: #"C:\dxmt.conf"#),
            baseEnvironment: [:],
            shaderCachePath: "/tmp/cache/dxmt-shaders"
        )
        expect(confFileEnv["DXMT_CONFIG_FILE"] == #"C:\dxmt.conf"# && confFileEnv["DXMT_CONFIG"] == nil, "DXMT_CONFIG_FILE isolates per-app dxmt.conf without global DXMT_CONFIG override")
        expect(
            confFileEnv["ROSETTA_ADVERTISE_AVX"] == "1" && confFileEnv["MTL_SHADER_VALIDATION"] == "0" && confFileEnv["MTL_DEBUG_LAYER"] == "0",
            "Enables Rosetta AVX2/FMA and disables Metal debug/validation overhead"
        )
        expect(
            confFileEnv["DXMT_ENABLE_NVEXT"] == nil && confFileEnv["DXMT_SHADER_CACHE"] == "1" && confFileEnv["DXMT_SHADER_CACHE_PATH"] == "/tmp/cache/dxmt-shaders",
            "Keeps experimental DXMT_ENABLE_NVEXT off by default and enables persistent DXMT shader cache"
        )
        expect(
            confFileEnv["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"] == "0" && confFileEnv["MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS"] == "1",
            "Enables MoltenVK async queue submits and Metal argument buffers"
        )
        let renderedConf = RuntimeEnvironmentBuilder.renderDXMTConfig(fpsCap: nil, metalFXScale: 1.33)
        expect(
            renderedConf.contains("dxmt.shaderMetalVersion = ") && renderedConf.contains("d3d11.maxTessFactor = 16") && renderedConf.contains("d3d11.metalSpatialUpscaleFactor = 1.33") && renderedConf.contains("[steamwebhelper.exe]") && renderedConf.contains("d3d11.preferredMaxFrameRate = 30"),
            "dxmt.conf configures Metal 3.2, maxTessFactor=16, MetalFX 1.33x, and isolates steamwebhelper.exe to 1.0x and 30 FPS"
        )

        let defaultSettings = AlloyPlaySettings()
        expect(
            defaultSettings.language == .en && defaultSettings.appearance == .dark && defaultSettings.fpsCap == .unlimited && defaultSettings.steamMode == .desktop && defaultSettings.metalFX == .off && defaultSettings.wineEngine == .msync,
            "Default settings use English, Dark mode, uncapped FPS, lightweight Desktop Steam, MetalFX Off, and MSync Wine engine"
        )
        expect(AppLanguage.allCases.map(\.rawValue) == ["en", "zh-Hans", "zh-Hant", "vi", "es"], "Supports EN, 简中, 繁中, VN, ES languages")
        let legacyDecoded = try? JSONDecoder().decode(AlloyPlaySettings.self, from: Data("{}".utf8))
        expect(
            legacyDecoded?.language == .en && legacyDecoded?.appearance == .dark && legacyDecoded?.fpsCap == .unlimited && legacyDecoded?.steamMode == .desktop && legacyDecoded?.metalFX == .off && legacyDecoded?.wineEngine == .msync,
            "Legacy settings JSON falls back to EN, Dark, uncapped FPS, Desktop Steam, MetalFX Off, and MSync engine"
        )
        expect(RuntimeCatalog.builtInDefault.components.wineMSync?.version == "wiage-11.13-msync", "Built-in catalog includes Wiage 11.13 MSync Wine engine")

        // 13. Extended Auto-Compat engine detection (Godot, GameMaker, Source 2, NW.js) & DXMT MoltenVK ICD passthrough
        let dxmtWithMvk = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true),
            options: LaunchOptions(backend: .dxmt),
            baseEnvironment: [:],
            moltenVKICDPath: "/tmp/runtime/moltenvk/MoltenVK_icd.json"
        )
        expect(dxmtWithMvk["VK_ICD_FILENAMES"] == "/tmp/runtime/moltenvk/MoltenVK_icd.json", "DXMT passes MoltenVK VK_ICD_FILENAMES for Vulkan titles")

        let godotDir = fakeSteamApps.appendingPathComponent("common/TestGodot", isDirectory: true)
        try? FileManager.default.createDirectory(at: godotDir, withIntermediateDirectories: true)
        try? Data().write(to: godotDir.appendingPathComponent("game.pck"))
        let godotReport = GameCompatibilityDetector().inspect(manifest: SteamAppManifest(appID: 888001, name: "Test Godot", installDir: "TestGodot"), steamAppsURL: fakeSteamApps, hasLocalD3DMetal: false)
        expect(godotReport.engine == .godot, "Auto-Compat detects Godot (.pck) engine")

        let gmDir = fakeSteamApps.appendingPathComponent("common/TestGM", isDirectory: true)
        try? FileManager.default.createDirectory(at: gmDir, withIntermediateDirectories: true)
        try? Data().write(to: gmDir.appendingPathComponent("data.win"))
        let gmReport = GameCompatibilityDetector().inspect(manifest: SteamAppManifest(appID: 888002, name: "Test GM", installDir: "TestGM"), steamAppsURL: fakeSteamApps, hasLocalD3DMetal: false)
        expect(gmReport.engine == .gameMaker, "Auto-Compat detects GameMaker (data.win) engine")

        let reporterPS = "99100 75.0 70000 C:\\Program Files (x86)\\Steam\\bin\\steamerrorreporter64.exe\n"
        let reporterParsed = SystemTelemetrySampler.parseWineProcessList(reporterPS)
        expect(reporterParsed.games.isEmpty, "Telemetry parser ignores steamerrorreporter64.exe")

        // 11. Remote CDN default & GitHub Releases update checker
        let defaultClient = RuntimeCatalogClient(environment: [:])
        expect(
            defaultClient.catalogURL?.absoluteString == "https://raw.githubusercontent.com/alloy-play/alloy-play/main/cdn/catalog.json",
            "Default RuntimeCatalogClient points to alloy-play/alloy-play remote CDN catalog"
        )
        let offlineClient = RuntimeCatalogClient(environment: ["ALLOYPLAY_OFFLINE_CATALOG": "1"])
        expect(offlineClient.catalogURL == nil, "ALLOYPLAY_OFFLINE_CATALOG=1 skips remote fetch")

        expect(AppUpdateChecker.isNewerVersion("v0.2.0", than: "0.1.0"), "Semver detects newer minor release")
        expect(AppUpdateChecker.isNewerVersion("0.1.1", than: "0.1.0"), "Semver detects newer patch release")
        expect(!AppUpdateChecker.isNewerVersion("v0.1.0", than: "0.1.0"), "Semver treats equal version as up to date")
        expect(!AppUpdateChecker.isNewerVersion("0.0.9", than: "0.1.0"), "Semver ignores older release")

        let sampleReleaseJSON = """
        {
          "tag_name": "v0.2.0",
          "html_url": "https://github.com/alloy-play/alloy-play/releases/tag/v0.2.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "AlloyPlay-arm64.dmg",
              "browser_download_url": "https://github.com/alloy-play/alloy-play/releases/download/v0.2.0/AlloyPlay-arm64.dmg"
            }
          ]
        }
        """.data(using: .utf8)!
        let parsedRelease = try? AppUpdateChecker.parseLatestRelease(from: sampleReleaseJSON, currentVersion: "0.1.0")
        expect(parsedRelease?.version == "0.2.0", "UpdateChecker parses newer GitHub release version")
        expect(
            parsedRelease?.dmgDownloadURL?.lastPathComponent == "AlloyPlay-arm64.dmg",
            "UpdateChecker extracts DMG asset download URL"
        )

        // 14. Steamwebhelper single-process wrapper safety (install, idempotent re-install, restore) & htmlcache lock cleanup
        let wrapperTestHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("alloyplay-wrapper-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: wrapperTestHome) }
        let testPaths = AlloyPlayPaths(baseDirectory: wrapperTestHome)
        let testSteamMgr = SteamManager(paths: testPaths)
        let testCefDir = testSteamMgr.steamDirectoryURL(inPrefix: "default")
            .appendingPathComponent("bin/cef/cef.win64", isDirectory: true)
        try? FileManager.default.createDirectory(at: testCefDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(
            at: testPaths.steamWebHelperWrapperURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let fakeValveBytes = Data("VALVE-ORIGINAL-STEAMWEBHELPER".utf8)
        let fakeWrapperBytes = Data("BIN-MAGE-STEAMWEBHELPER-WRAPPER-v1-END".utf8)
        let targetWebHelper = testCefDir.appendingPathComponent("steamwebhelper.exe")
        let backupWebHelper = testCefDir.appendingPathComponent("steamwebhelper_real.exe")
        try? fakeValveBytes.write(to: targetWebHelper)
        try? fakeWrapperBytes.write(to: testPaths.steamWebHelperWrapperURL)

        let testPackageDir = testSteamMgr.steamDirectoryURL(inPrefix: "default")
            .appendingPathComponent("package", isDirectory: true)
        try? FileManager.default.createDirectory(at: testPackageDir, withIntermediateDirectories: true)
        let pendingManifest = testPackageDir.appendingPathComponent("steam_client_win64")
        let installedManifest = testPackageDir.appendingPathComponent("steam_client_win64.installed")
        try? Data("pending".utf8).write(to: pendingManifest)
        try? Data("installed".utf8).write(to: installedManifest)

        let enabledOnce = testSteamMgr.configureSteamWebHelperWrapper(inPrefix: "default", enable: true)
        expect(enabledOnce, "Wrapper installs cleanly when Valve binary is present")
        expect(SteamManager.fileContainsWrapperMarker(at: targetWebHelper), "Deployed steamwebhelper.exe contains wrapper marker")
        expect(!SteamManager.fileContainsWrapperMarker(at: backupWebHelper), "Backup steamwebhelper_real.exe preserves Valve binary (no fork loop)")
        expect(!FileManager.default.fileExists(atPath: pendingManifest.path), "Wrapper setup clears stale pending steam_client_win64 manifest")
        expect(FileManager.default.fileExists(atPath: installedManifest.path), "Wrapper setup preserves steam_client_win64.installed")

        let enabledTwice = testSteamMgr.configureSteamWebHelperWrapper(inPrefix: "default", enable: true)
        expect(enabledTwice && !SteamManager.fileContainsWrapperMarker(at: backupWebHelper), "Re-enabling wrapper keeps Valve backup untouched")

        let restored = testSteamMgr.configureSteamWebHelperWrapper(inPrefix: "default", enable: false)
        expect(restored && !SteamManager.fileContainsWrapperMarker(at: targetWebHelper), "Disabling wrapper unlocks uchg and restores original Valve binary")

        let fakeCacheDir = testPaths.prefixDirectory(named: "default")
            .appendingPathComponent("drive_c/users/tester/AppData/Local/Steam/htmlcache", isDirectory: true)
        try? FileManager.default.createDirectory(at: fakeCacheDir, withIntermediateDirectories: true)
        let staleLock = fakeCacheDir.appendingPathComponent("SingletonLock")
        let normalFile = fakeCacheDir.appendingPathComponent("Cookies")
        try? Data("lock".utf8).write(to: staleLock)
        try? Data("data".utf8).write(to: normalFile)
        testSteamMgr.cleanStaleSteamHTMLCacheLocks(inPrefix: "default")
        expect(!FileManager.default.fileExists(atPath: staleLock.path), "Removes stale SingletonLock from htmlcache")
        expect(FileManager.default.fileExists(atPath: normalFile.path), "Preserves normal files in htmlcache")

        let fakeDXMTHeader = Data("MZ\0\0paddingWine builtin DLLtail".utf8)
        let nativeReadyHeader = PrefixManager.clearWineBuiltinStubMarker(in: fakeDXMTHeader)
        expect(
            nativeReadyHeader.count == fakeDXMTHeader.count
                && nativeReadyHeader.range(of: Data("Wine builtin DLL".utf8)) == nil
                && nativeReadyHeader.range(of: Data("DXMT native  DLL".utf8)) != nil,
            "PrefixManager clears Wine builtin DOS stub marker so DXMT loads via native override on Wiage"
        )

        if failures > 0 {
            fputs("FAILED: \(failures) assertion(s) failed.\n", stderr)
            exit(1)
        }
        print("All AlloyPlayCore checks passed!")
    }
}
#endif
