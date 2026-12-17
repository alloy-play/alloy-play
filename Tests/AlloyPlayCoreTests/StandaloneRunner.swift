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
            steamDefaults.buildSteamArguments() == ["-gamepadui", "-no-cef-sandbox"],
            "SteamLaunchOptions builds -gamepadui + -no-cef-sandbox defaults"
        )
        let steamManager = SteamManager(paths: AlloyPlayPaths(environment: ["ALLOYPLAY_HOME": "/tmp/alloyplay-steam"]))
        expect(
            steamManager.steamExecutableURL(inPrefix: "default").path.hasSuffix("drive_c/Program Files (x86)/Steam/steam.exe"),
            "SteamManager resolves drive_c/Program Files (x86)/Steam/steam.exe"
        )

        if failures > 0 {
            fputs("FAILED: \(failures) assertion(s) failed.\n", stderr)
            exit(1)
        }
        print("All AlloyPlayCore checks passed!")
    }
}
#endif
