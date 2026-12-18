import XCTest
@testable import AlloyPlayCore

final class AlloyPlayCoreTests: XCTestCase {
    func testEnvironmentBuilderConfiguresDXMTAndMetalHUD() {
        let manifest = RuntimeManifest(
            installedAt: "2026-12-17T00:00:00Z",
            wineVersion: "staging-11.23",
            dxmtVersion: "v0.81",
            wineBinaryPath: "/tmp/runtime/wine/bin/wine",
            wineserverBinaryPath: "/tmp/runtime/wine/bin/wineserver",
            dxmtRootPath: "/tmp/runtime/dxmt"
        )
        let prefix = URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true)
        let env = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: prefix,
            options: LaunchOptions(backend: .dxmt, enableMetalHUD: true, enableMsync: true),
            baseEnvironment: ["PATH": "/usr/bin:/bin"]
        )

        XCTAssertEqual(env["WINEPREFIX"], "/tmp/prefixes/default")
        XCTAssertEqual(env["WINEARCH"], "win64")
        XCTAssertEqual(env["WINEMSYNC"], "1")
        XCTAssertNil(env["WINEESYNC"])
        XCTAssertEqual(env["MTL_HUD_ENABLED"], "1")
        XCTAssertTrue(env["PATH"]?.hasPrefix("/tmp/runtime/wine/bin:") == true)
        XCTAssertTrue(env["DYLD_FALLBACK_LIBRARY_PATH"]?.contains("/tmp/runtime/wine/lib") == true)
        XCTAssertTrue(env["WINEDLLOVERRIDES"]?.contains("d3d11=n") == true)
        XCTAssertTrue(env["WINEDLLOVERRIDES"]?.contains("winemetal=b") == true)
        XCTAssertEqual(env["DXMT_ALLOW_CROSS_PROCESS_SWAPCHAIN"], "1")
    }

    func testEnvironmentBuilderConfiguresDXVKWithMoltenVKICD() {
        let manifest = RuntimeManifest(
            installedAt: "2026-12-17T00:00:00Z",
            wineVersion: "staging-11.23",
            dxmtVersion: "v0.81",
            dxvkVersion: "v1.10.3",
            moltenVKVersion: "v1.4.2",
            wineBinaryPath: "/tmp/runtime/wine/bin/wine",
            wineserverBinaryPath: "/tmp/runtime/wine/bin/wineserver",
            dxmtRootPath: "/tmp/runtime/dxmt",
            dxvkRootPath: "/tmp/runtime/dxvk",
            moltenVKRootPath: "/tmp/runtime/moltenvk"
        )
        let env = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/dxvk"),
            options: LaunchOptions(backend: .dxvk, enableMetalHUD: false, enableEsync: true, enableMsync: false),
            baseEnvironment: [:],
            moltenVKICDPath: "/tmp/runtime/moltenvk/MoltenVK_icd.json"
        )

        XCTAssertEqual(env["DXVK_ASYNC"], "1")
        XCTAssertEqual(env["WINEESYNC"], "1")
        XCTAssertEqual(env["VK_ICD_FILENAMES"], "/tmp/runtime/moltenvk/MoltenVK_icd.json")
        XCTAssertTrue(env["WINEDLLOVERRIDES"]?.contains("d3d9=n") == true)
    }

    func testSteamManifestParserExtractsAppMetadata() {
        let sample = """
        "AppState"
        {
            "appid"        "1145360"
            "Universe"     "1"
            "name"         "Hades"
            "StateFlags"   "4"
            "installdir"   "Hades"
            "SizeOnDisk"   "11223344556"
            "UserConfig"
            {
                "language" "english"
            }
        }
        """

        let parsed = SteamManifestParser().parse(contents: sample)
        XCTAssertEqual(
            parsed,
            SteamAppManifest(appID: 1145360, name: "Hades", installDir: "Hades", sizeOnDisk: 11_223_344_556)
        )
    }

    func testPathsRespectsEnvironmentOverride() {
        let paths = AlloyPlayPaths(environment: ["ALLOYPLAY_HOME": "/tmp/custom-alloyplay"])
        XCTAssertEqual(paths.baseDirectory.path, "/tmp/custom-alloyplay")
        XCTAssertEqual(paths.manifestURL.path, "/tmp/custom-alloyplay/runtime/manifest.json")
        XCTAssertEqual(paths.prefixDirectory(named: "steam").path, "/tmp/custom-alloyplay/prefixes/steam")
    }

    func testCatalogArtifactIncludesPrimaryAndMirrorURLs() throws {
        let json = """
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
        let catalog = try JSONDecoder().decode(RuntimeCatalog.self, from: Data(json.utf8))
        XCTAssertEqual(catalog.channel, "staging")
        XCTAssertEqual(catalog.components.wine.candidateURLs.count, 2)
        XCTAssertEqual(catalog.components.dxmt.archiveFormat, .tarGZ)
    }

    func testVerifySHA256MatchesExpectedDigest() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("alloyplay-sha-\(UUID().uuidString)")
        try Data("alloyplay".utf8).write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        // sha256("alloyplay")
        let expected = "4ba8e40951b014edb6228bfe7654be3ee81f61c5fed08804bae76e9f87e10d3d"
        XCTAssertTrue(try RuntimeBootstrapper.verifySHA256(of: tmp, expectedHex: expected))
        XCTAssertFalse(try RuntimeBootstrapper.verifySHA256(of: tmp, expectedHex: "0000"))
    }

    func testSteamLaunchOptionsBuildsLightweightDesktopAndBigPictureFlags() {
        let defaults = SteamLaunchOptions()
        XCTAssertEqual(defaults.buildSteamArguments(), ["-no-cef-sandbox"])

        let bigPicture = SteamLaunchOptions(gamepadUI: true, disableCEFSandbox: true, disableCEFGPU: false)
        XCTAssertEqual(bigPicture.buildSteamArguments(), ["-gamepadui", "-no-cef-sandbox"])

        let safeCEF = SteamLaunchOptions(gamepadUI: false, disableCEFSandbox: true, disableCEFGPU: true, extraSteamArgs: ["-silent"])
        XCTAssertEqual(safeCEF.buildSteamArguments(), ["-no-cef-sandbox", "-cef-disable-gpu", "-silent"])
    }

    func testEnvironmentBuilderConfiguresMetalFXSpatialUpscaling() {
        let manifest = RuntimeManifest(
            installedAt: "2026-12-17T00:00:00Z",
            wineVersion: "staging-11.23",
            dxmtVersion: "v0.81",
            wineBinaryPath: "/tmp/runtime/wine/bin/wine",
            wineserverBinaryPath: "/tmp/runtime/wine/bin/wineserver",
            dxmtRootPath: "/tmp/runtime/dxmt"
        )
        let env = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true),
            options: LaunchOptions(backend: .dxmt, fpsCap: nil, metalFXScale: 1.5),
            baseEnvironment: [:]
        )
        XCTAssertEqual(env["DXMT_METALFX_SPATIAL_SWAPCHAIN"], "1")
        XCTAssertEqual(env["DXMT_CONFIG"], "d3d11.preferredMaxFrameRate=0;d3d11.metalSpatialUpscaleFactor=1.5")

        let fileEnv = RuntimeEnvironmentBuilder().buildEnvironment(
            manifest: manifest,
            prefixURL: URL(fileURLWithPath: "/tmp/prefixes/default", isDirectory: true),
            options: LaunchOptions(backend: .dxmt, fpsCap: nil, metalFXScale: 1.33, dxmtConfigFilePath: #"C:\dxmt.conf"#),
            baseEnvironment: [:],
            shaderCachePath: "/tmp/cache/dxmt-shaders"
        )
        XCTAssertEqual(fileEnv["DXMT_CONFIG_FILE"], #"C:\dxmt.conf"#)
        XCTAssertNil(fileEnv["DXMT_CONFIG"])
        XCTAssertEqual(fileEnv["DXMT_METALFX_SPATIAL_SWAPCHAIN"], "1")
        XCTAssertNil(fileEnv["DXMT_ENABLE_NVEXT"])
        XCTAssertEqual(fileEnv["DXMT_SHADER_CACHE"], "1")
        XCTAssertEqual(fileEnv["DXMT_SHADER_CACHE_PATH"], "/tmp/cache/dxmt-shaders")
        XCTAssertEqual(fileEnv["ROSETTA_ADVERTISE_AVX"], "1")
        XCTAssertEqual(fileEnv["MTL_SHADER_VALIDATION"], "0")
        XCTAssertEqual(fileEnv["MVK_CONFIG_LOG_LEVEL"], "0")
        XCTAssertEqual(fileEnv["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"], "0")
        XCTAssertEqual(fileEnv["MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS"], "1")
        XCTAssertEqual(AlloyPlaySettings().wineEngine, .msync)

        let rendered = RuntimeEnvironmentBuilder.renderDXMTConfig(fpsCap: nil, metalFXScale: 1.33)
        XCTAssertTrue(rendered.contains("dxmt.shaderMetalVersion = "))
        XCTAssertTrue(rendered.contains("d3d11.maxTessFactor = 16"))
        XCTAssertTrue(rendered.contains("d3d11.metalSpatialUpscaleFactor = 1.33"))
        XCTAssertTrue(rendered.contains("[steamwebhelper.exe]"))
    }

    func testSteamManagerResolvesExpectedPrefixPaths() {
        let paths = AlloyPlayPaths(environment: ["ALLOYPLAY_HOME": "/tmp/alloyplay-steam-test"])
        let manager = SteamManager(paths: paths)
        XCTAssertEqual(
            manager.steamExecutableURL(inPrefix: "default").path,
            "/tmp/alloyplay-steam-test/prefixes/default/drive_c/Program Files (x86)/Steam/steam.exe"
        )
        XCTAssertEqual(
            manager.steamAppsURL(inPrefix: "default").path,
            "/tmp/alloyplay-steam-test/prefixes/default/drive_c/Program Files (x86)/Steam/steamapps"
        )
    }
}
