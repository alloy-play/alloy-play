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
        expect(dxmtEnv["WINEDLLOVERRIDES"]?.contains("winemetal=n") == true, "DXMT overrides winemetal=n")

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

        if failures > 0 {
            fputs("FAILED: \(failures) assertion(s) failed.\n", stderr)
            exit(1)
        }
        print("All AlloyPlayCore checks passed!")
    }
}
#endif
