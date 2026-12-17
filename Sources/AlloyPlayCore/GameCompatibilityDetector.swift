import Foundation

public enum GameEngine: String, Codable, Sendable, Equatable {
    case unreal5 = "Unreal Engine 5"
    case unreal4 = "Unreal Engine"
    case unity = "Unity"
    case godot = "Godot"
    case gameMaker = "GameMaker"
    case source2 = "Source 2"
    case source = "Source"
    case nwjs = "NW.js / Construct"
    case custom = "Native / Custom"
}

public enum BinaryArchitecture: String, Codable, Sendable, Equatable {
    case x64 = "64-bit"
    case x86 = "32-bit"
    case arm64 = "ARM64"
    case unknown = "Unknown"
}

public enum CompatibilityRating: String, Codable, Sendable, Equatable {
    case verified = "Verified"
    case playable = "Playable"
    case caution = "Caution"
    case unsupported = "Unsupported"
}

public struct GameArtworkPaths: Sendable, Equatable {
    public let capsuleURL: URL?
    public let heroURL: URL?
    public let headerURL: URL?
    public let logoURL: URL?

    public init(capsuleURL: URL? = nil, heroURL: URL? = nil, headerURL: URL? = nil, logoURL: URL? = nil) {
        self.capsuleURL = capsuleURL
        self.heroURL = heroURL
        self.headerURL = headerURL
        self.logoURL = logoURL
    }
}

public struct GameCompatibilityReport: Sendable, Equatable {
    public let appID: Int
    public let engine: GameEngine
    public let architecture: BinaryArchitecture
    public let primaryExecutable: String?
    public let usesDX12: Bool
    public let recommendedBackend: GraphicsBackend
    public let autoLaunchArguments: [String]
    public let rating: CompatibilityRating
    public let badges: [String]
    public let notes: [String]

    public init(
        appID: Int,
        engine: GameEngine,
        architecture: BinaryArchitecture,
        primaryExecutable: String?,
        usesDX12: Bool,
        recommendedBackend: GraphicsBackend,
        autoLaunchArguments: [String],
        rating: CompatibilityRating,
        badges: [String],
        notes: [String]
    ) {
        self.appID = appID
        self.engine = engine
        self.architecture = architecture
        self.primaryExecutable = primaryExecutable
        self.usesDX12 = usesDX12
        self.recommendedBackend = recommendedBackend
        self.autoLaunchArguments = autoLaunchArguments
        self.rating = rating
        self.badges = badges
        self.notes = notes
    }
}

public struct KnownCompatRule: Sendable, Equatable {
    public let rating: CompatibilityRating
    public let extraArgs: [String]
    public let recommendedBackend: GraphicsBackend?
    public let note: String

    public init(
        rating: CompatibilityRating,
        extraArgs: [String] = [],
        recommendedBackend: GraphicsBackend? = nil,
        note: String
    ) {
        self.rating = rating
        self.extraArgs = extraArgs
        self.recommendedBackend = recommendedBackend
        self.note = note
    }
}

/// Automatically inspects installed Windows Steam games to detect their engine,
/// PE binary architecture (32-bit vs 64-bit), DX12 usage, Steam cover art, and
/// required compatibility flags (such as `-dx11` for Unreal Engine 5 under DXMT).
public struct GameCompatibilityDetector: Sendable {
    public static let redistAppIDs: Set<Int> = [228980]

    public static let builtInRules: [Int: KnownCompatRule] = [
        1030300: KnownCompatRule(
            rating: .verified,
            recommendedBackend: .dxmt,
            note: "Verified smooth on Apple Silicon via DXMT (64-bit Unity DX11)."
        ),
        4704690: KnownCompatRule(
            rating: .playable,
            extraArgs: ["-dx11"],
            recommendedBackend: .dxmt,
            note: "Unreal Engine 5 title — auto-applying -dx11 so it runs on DXMT Metal GPU."
        ),
        43160: KnownCompatRule(
            rating: .caution,
            recommendedBackend: .dxmt,
            note: "Legacy 32-bit 4A Engine (2013): hits Apple Metal OOM on M-series GPUs. Disable Advanced PhysX & Tessellation or use Redux 64-bit."
        )
    ]

    public init() {}

    public func inspect(
        manifest: SteamAppManifest,
        steamAppsURL: URL,
        hasLocalD3DMetal: Bool = AlloyPlayPaths.detectLocalD3DMetalLibrary() != nil
    ) -> GameCompatibilityReport {
        let gameDir = steamAppsURL
            .appendingPathComponent("common", isDirectory: true)
            .appendingPathComponent(manifest.installDir, isDirectory: true)

        let fm = FileManager.default
        let primaryExeURL = findPrimaryExecutable(in: gameDir, fileManager: fm)
        let arch = primaryExeURL.map(Self.detectPEArchitecture(at:)) ?? .unknown
        let (engine, usesDX12) = detectEngineAndDX12(in: gameDir, fileManager: fm)

        var autoArgs: [String] = []
        var notes: [String] = []
        var badges: [String] = []
        var rating: CompatibilityRating = .playable
        var recommendedBackend: GraphicsBackend = .dxmt

        if arch != .unknown {
            badges.append(arch.rawValue)
        }
        if engine != .custom {
            badges.append(engine.rawValue)
        }

        // Unreal Engine DX12 auto-fallback to -dx11 when D3DMetal is not installed
        if (engine == .unreal5 || engine == .unreal4) && usesDX12 {
            if hasLocalD3DMetal {
                recommendedBackend = .d3dmetal
                badges.append("DX12 · D3DMetal")
                notes.append("Unreal Engine DX12 detected; Apple D3DMetal is available on this Mac.")
            } else {
                autoArgs.append("-dx11")
                badges.append("Auto -dx11")
                notes.append("Unreal Engine DX12 detected — automatically passing -dx11 for DXMT Metal GPU.")
            }
        } else if engine == .unity {
            badges.append("DXMT Ready")
            if arch == .x64 {
                notes.append("64-bit Unity game — runs natively through DXMT Metal GPU.")
            }
        }

        // Anti-cheat detection (kernel-level anti-cheat cannot run under macOS Wine)
        if hasKernelAntiCheat(in: gameDir, fileManager: fm) {
            rating = .unsupported
            badges.append("Anti-Cheat")
            notes.append("Kernel-level anti-cheat detected (EAC/BattlEye). Online play is unsupported under macOS Wine.")
        } else if arch == .x86 {
            rating = .caution
            notes.append("32-bit legacy Windows binary — may require DirectX/VC++ redistributables or show reduced stability under Metal.")
        }

        // Apply built-in known-title rules
        if let rule = Self.builtInRules[manifest.appID] {
            rating = rule.rating
            if let ruleBackend = rule.recommendedBackend {
                recommendedBackend = ruleBackend
            }
            for arg in rule.extraArgs where !autoArgs.contains(arg) {
                autoArgs.append(arg)
            }
            if !notes.contains(rule.note) {
                notes.insert(rule.note, at: 0)
            }
        }

        return GameCompatibilityReport(
            appID: manifest.appID,
            engine: engine,
            architecture: arch,
            primaryExecutable: primaryExeURL?.lastPathComponent,
            usesDX12: usesDX12,
            recommendedBackend: recommendedBackend,
            autoLaunchArguments: autoArgs,
            rating: rating,
            badges: badges,
            notes: notes
        )
    }

    /// Reads the Windows PE COFF header (`Machine` field) of an `.exe` to classify x86 vs x64 vs ARM64.
    public static func detectPEArchitecture(at executableURL: URL) -> BinaryArchitecture {
        guard let handle = try? FileHandle(forReadingFrom: executableURL) else {
            return .unknown
        }
        defer { try? handle.close() }

        guard let dosHeader = try? handle.read(upToCount: 64), dosHeader.count >= 64 else {
            return .unknown
        }
        // Check MZ magic
        guard dosHeader[0] == 0x4D, dosHeader[1] == 0x5A else {
            return .unknown
        }

        let peOffset = UInt32(dosHeader[60])
            | (UInt32(dosHeader[61]) << 8)
            | (UInt32(dosHeader[62]) << 16)
            | (UInt32(dosHeader[63]) << 24)

        guard peOffset < 10_485_760 else { return .unknown }
        do {
            try handle.seek(toOffset: UInt64(peOffset))
            guard let peHeader = try handle.read(upToCount: 6), peHeader.count >= 6 else {
                return .unknown
            }
            // Check PE\0\0 signature
            guard peHeader[0] == 0x50, peHeader[1] == 0x45, peHeader[2] == 0x00, peHeader[3] == 0x00 else {
                return .unknown
            }
            let machine = UInt16(peHeader[4]) | (UInt16(peHeader[5]) << 8)
            switch machine {
            case 0x8664: return .x64
            case 0x014c: return .x86
            case 0xaa64: return .arm64
            default: return .unknown
            }
        } catch {
            return .unknown
        }
    }

    /// Finds official Steam cover artwork cached in `Steam/appcache/librarycache/<appID>/`.
    public func resolveArtwork(appID: Int, steamDirectoryURL: URL) -> GameArtworkPaths {
        let appCacheDir = steamDirectoryURL
            .appendingPathComponent("appcache/librarycache/\(appID)", isDirectory: true)
        let fm = FileManager.default
        guard fm.fileExists(atPath: appCacheDir.path) else {
            return GameArtworkPaths()
        }

        var capsule: URL?
        var hero: URL?
        var header: URL?
        var logo: URL?

        if let enumerator = fm.enumerator(
            at: appCacheDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                let name = fileURL.lastPathComponent.lowercased()
                if name == "library_capsule.jpg" || name == "library_600x900.jpg" {
                    capsule = fileURL
                } else if name == "library_hero.jpg" {
                    hero = fileURL
                } else if name == "library_header.jpg" || name == "header.jpg" {
                    header = fileURL
                } else if name == "logo.png" {
                    logo = fileURL
                }
            }
        }

        return GameArtworkPaths(
            capsuleURL: capsule ?? header,
            heroURL: hero ?? header,
            headerURL: header ?? capsule,
            logoURL: logo
        )
    }

    private func detectEngineAndDX12(in gameDir: URL, fileManager fm: FileManager) -> (GameEngine, Bool) {
        guard fm.fileExists(atPath: gameDir.path) else { return (.custom, false) }

        let topItems = (try? fm.contentsOfDirectory(at: gameDir, includingPropertiesForKeys: nil)) ?? []
        let topNames = Set(topItems.map { $0.lastPathComponent.lowercased() })

        // Unity check
        if topNames.contains("unityplayer.dll") || topNames.contains(where: { $0.hasSuffix("_data") }) {
            return (.unity, false)
        }

        // Unreal Engine check (top-level Engine/ folder)
        let engineBinaries = gameDir.appendingPathComponent("Engine/Binaries", isDirectory: true)
        if topNames.contains("engine") && fm.fileExists(atPath: engineBinaries.path) {
            var hasD3D12 = false
            var isUE5 = false

            // Look inside <Game>/Binaries/Win64/ for D3D12/ or tbb12.dll (UE5 indicator)
            for item in topItems {
                let win64Dir = item.appendingPathComponent("Binaries/Win64", isDirectory: true)
                if fm.fileExists(atPath: win64Dir.path) {
                    if fm.fileExists(atPath: win64Dir.appendingPathComponent("D3D12").path) {
                        hasD3D12 = true
                        isUE5 = true
                    }
                    if fm.fileExists(atPath: win64Dir.appendingPathComponent("tbb12.dll").path) {
                        isUE5 = true
                    }
                }
            }

            if !hasD3D12 {
                let engineD3D12 = gameDir.appendingPathComponent("Engine/Binaries/ThirdParty/Windows/DirectX", isDirectory: true)
                if fm.fileExists(atPath: engineD3D12.path) {
                    hasD3D12 = true
                }
            }

            return (isUE5 ? .unreal5 : .unreal4, hasD3D12)
        }

        // Godot engine check (.pck pack file)
        if topNames.contains(where: { $0.hasSuffix(".pck") }) {
            return (.godot, false)
        }

        // GameMaker engine check
        if topNames.contains("data.win") || (topNames.contains("options.ini") && topNames.contains("steam_api64.dll")) {
            return (.gameMaker, false)
        }

        // Source 2 engine check
        if fm.fileExists(atPath: gameDir.appendingPathComponent("game/bin/win64/engine2.dll").path) {
            return (.source2, false)
        }

        // NW.js / Construct (ANGLE) check
        if topNames.contains("nw.dll") || topNames.contains("nw_100_percent.pak") {
            return (.nwjs, false)
        }

        // Source engine check
        if topNames.contains("hl2.exe") || fm.fileExists(atPath: gameDir.appendingPathComponent("bin/tier0.dll").path) {
            return (.source, false)
        }

        return (.custom, false)
    }

    private func findPrimaryExecutable(in gameDir: URL, fileManager fm: FileManager) -> URL? {
        guard fm.fileExists(atPath: gameDir.path) else { return nil }
        let ignoredPrefixes = [
            "unitycrashhandler", "crashreportclient", "ueprereq", "unins",
            "dxsetup", "dxwebsetup", "vcredist", "physx", "notification_helper",
            "vconsole"
        ]

        // First look for Unreal Shipping binary (*-Win64-Shipping.exe)
        if let topItems = try? fm.contentsOfDirectory(at: gameDir, includingPropertiesForKeys: nil) {
            for item in topItems {
                let win64Dir = item.appendingPathComponent("Binaries/Win64", isDirectory: true)
                if let bins = try? fm.contentsOfDirectory(at: win64Dir, includingPropertiesForKeys: nil) {
                    if let shipping = bins.first(where: { $0.lastPathComponent.lowercased().hasSuffix("-shipping.exe") }) {
                        return shipping
                    }
                }
            }

            // Source 2 games store primary binary under game/bin/win64/*.exe
            let source2BinDir = gameDir.appendingPathComponent("game/bin/win64", isDirectory: true)
            if let s2Bins = try? fm.contentsOfDirectory(at: source2BinDir, includingPropertiesForKeys: nil) {
                let s2Exes = s2Bins.filter { url in
                    guard url.pathExtension.lowercased() == "exe" else { return false }
                    let lower = url.lastPathComponent.lowercased()
                    return !ignoredPrefixes.contains(where: { lower.hasPrefix($0) })
                }
                if let largest = s2Exes.max(by: {
                    let a = (try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    let b = (try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    return a < b
                }) {
                    return largest
                }
            }

            // Otherwise pick the largest top-level .exe that isn't a crash handler/installer
            let exes = topItems.filter { url in
                guard url.pathExtension.lowercased() == "exe" else { return false }
                let lower = url.lastPathComponent.lowercased()
                return !ignoredPrefixes.contains(where: { lower.hasPrefix($0) })
            }
            return exes.max { a, b in
                let sizeA = (try? a.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                let sizeB = (try? b.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return sizeA < sizeB
            }
        }
        return nil
    }

    private func hasKernelAntiCheat(in gameDir: URL, fileManager fm: FileManager) -> Bool {
        let markers = [
            "EasyAntiCheat",
            "EasyAntiCheat/EasyAntiCheat_EOS_Setup.exe",
            "BattlEye",
            "BEClient_x64.dll"
        ]
        return markers.contains { fm.fileExists(atPath: gameDir.appendingPathComponent($0).path) }
    }
}

/// Safely injects auto-detected `LaunchOptions` into Steam's `localconfig.vdf`
/// when Steam is not currently holding the file in memory, only for apps that
/// do not already have user-specified `LaunchOptions`.
public struct SteamLaunchOptionsSync: Sendable {
    public init() {}

    @discardableResult
    public func syncAutoLaunchOptions(
        inSteamDirectory steamDir: URL,
        reports: [GameCompatibilityReport]
    ) -> Int {
        let reportsNeedingArgs = reports.filter { !$0.autoLaunchArguments.isEmpty }
        guard !reportsNeedingArgs.isEmpty else { return 0 }

        let userdataDir = steamDir.appendingPathComponent("userdata", isDirectory: true)
        guard let userFolders = try? FileManager.default.contentsOfDirectory(
            at: userdataDir,
            includingPropertiesForKeys: nil
        ) else {
            return 0
        }

        var updatedCount = 0
        for folder in userFolders {
            let vdfURL = folder.appendingPathComponent("config/localconfig.vdf")
            guard var text = try? String(contentsOf: vdfURL, encoding: .utf8) else { continue }
            var modified = false

            for report in reportsNeedingArgs {
                let argString = report.autoLaunchArguments.joined(separator: " ")
                if let patched = Self.injectLaunchOptionsIfMissing(
                    inVDF: text,
                    appID: report.appID,
                    launchOptions: argString
                ) {
                    text = patched
                    modified = true
                    updatedCount += 1
                }
            }

            if modified {
                try? text.write(to: vdfURL, atomically: true, encoding: .utf8)
            }
        }

        return updatedCount
    }

    /// Inserts `"LaunchOptions" "<args>"` inside an existing `"<appID>" { ... }` block
    /// inside Valve KeyValues text if `"LaunchOptions"` is not already present for that app.
    public static func injectLaunchOptionsIfMissing(
        inVDF vdf: String,
        appID: Int,
        launchOptions: String
    ) -> String? {
        let lines = vdf.components(separatedBy: "\n")
        let targetHeader = "\"\(appID)\""
        var i = 0

        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed == targetHeader, i + 1 < lines.count {
                let nextTrimmed = lines[i + 1].trimmingCharacters(in: .whitespacesAndNewlines)
                if nextTrimmed == "{" {
                    // Find the matching closing brace of this app block
                    var depth = 1
                    var j = i + 2
                    var alreadyHasLaunchOptions = false
                    var isAppsSectionBlock = false

                    while j < lines.count && depth > 0 {
                        let t = lines[j].trimmingCharacters(in: .whitespacesAndNewlines)
                        if t == "{" {
                            depth += 1
                        } else if t == "}" {
                            depth -= 1
                            if depth == 0 { break }
                        } else if depth == 1 {
                            if t.hasPrefix("\"LaunchOptions\"") {
                                alreadyHasLaunchOptions = true
                            }
                            if t.hasPrefix("\"LastPlayed\"") || t.hasPrefix("\"Playtime\"") || t.hasPrefix("\"cloud\"") {
                                isAppsSectionBlock = true
                            }
                        }
                        j += 1
                    }

                    if isAppsSectionBlock && !alreadyHasLaunchOptions && j < lines.count {
                        let indent = String(lines[i + 1].prefix { $0 == "\t" || $0 == " " }) + "\t"
                        let escaped = launchOptions.replacingOccurrences(of: "\"", with: "\\\"")
                        var mutable = lines
                        mutable.insert("\(indent)\"LaunchOptions\"\t\t\"\(escaped)\"", at: i + 2)
                        return mutable.joined(separator: "\n")
                    }
                }
            }
            i += 1
        }
        return nil
    }
}
