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
        XCTAssertTrue(env["WINEDLLOVERRIDES"]?.contains("d3d11=n") == true)
        XCTAssertTrue(env["WINEDLLOVERRIDES"]?.contains("winemetal=n") == true)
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
}
