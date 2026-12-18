import Foundation

public enum HUDCorner: String, Codable, CaseIterable, Sendable, Equatable {
    case topRight = "Top Right"
    case topLeft = "Top Left"
    case bottomRight = "Bottom Right"
    case bottomLeft = "Bottom Left"
}

public enum AppAppearance: String, Codable, CaseIterable, Sendable, Equatable {
    case dark
    case light
    case system
}

public enum AppLanguage: String, Codable, CaseIterable, Sendable, Equatable {
    case en = "en"
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case vi = "vi"
    case es = "es"

    public var nativeDisplayName: String {
        switch self {
        case .en: return "English"
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .vi: return "Tiếng Việt"
        case .es: return "Español"
        }
    }

    public var shortCode: String {
        switch self {
        case .en: return "EN"
        case .zhHans: return "简中"
        case .zhHant: return "繁中"
        case .vi: return "VN"
        case .es: return "ES"
        }
    }
}

public enum FPSCap: Int, Codable, CaseIterable, Sendable, Equatable {
    case unlimited = 0
    case fps30 = 30
    case fps60 = 60
    case fps120 = 120

    public var optionalValue: Int? {
        rawValue > 0 ? rawValue : nil
    }
}

public enum SteamMode: String, Codable, CaseIterable, Sendable, Equatable {
    case desktop
    case bigPicture
}

public enum WineEngine: String, Codable, CaseIterable, Sendable, Equatable {
    case msync
    case standard
}

public enum MetalFXMode: String, Codable, CaseIterable, Sendable, Equatable {
    case off
    case ultraQuality
    case quality
    case performance

    public var upscaleFactor: Double? {
        switch self {
        case .off: return nil
        case .ultraQuality: return 1.33
        case .quality: return 1.5
        case .performance: return 2.0
        }
    }

    public var shortLabel: String {
        switch self {
        case .off: return "Off"
        case .ultraQuality: return "1.33×"
        case .quality: return "1.5×"
        case .performance: return "2.0×"
        }
    }

    public var formattedFactor: String? {
        switch self {
        case .off: return nil
        case .ultraQuality: return "1.33"
        case .quality: return "1.5"
        case .performance: return "2.0"
        }
    }
}

public struct AlloyPlaySettings: Codable, Sendable, Equatable {
    public var debugMode: Bool
    public var hudCorner: HUDCorner
    public var defaultBackend: GraphicsBackend
    public var autoSyncSteamLaunchOptions: Bool
    public var enableMetalHUD: Bool
    public var appearance: AppAppearance
    public var language: AppLanguage
    public var fpsCap: FPSCap
    public var steamMode: SteamMode
    public var metalFX: MetalFXMode
    public var wineEngine: WineEngine

    public init(
        debugMode: Bool = false,
        hudCorner: HUDCorner = .topRight,
        defaultBackend: GraphicsBackend = .dxmt,
        autoSyncSteamLaunchOptions: Bool = true,
        enableMetalHUD: Bool = false,
        appearance: AppAppearance = .dark,
        language: AppLanguage = .en,
        fpsCap: FPSCap = .unlimited,
        steamMode: SteamMode = .desktop,
        metalFX: MetalFXMode = .off,
        wineEngine: WineEngine = .msync
    ) {
        self.debugMode = debugMode
        self.hudCorner = hudCorner
        self.defaultBackend = defaultBackend
        self.autoSyncSteamLaunchOptions = autoSyncSteamLaunchOptions
        self.enableMetalHUD = enableMetalHUD
        self.appearance = appearance
        self.language = language
        self.fpsCap = fpsCap
        self.steamMode = steamMode
        self.metalFX = metalFX
        self.wineEngine = wineEngine
    }

    public var effectiveMetalHUD: Bool {
        debugMode || enableMetalHUD
    }

    private enum CodingKeys: String, CodingKey {
        case debugMode, hudCorner, defaultBackend, autoSyncSteamLaunchOptions, enableMetalHUD, appearance, language, fpsCap, steamMode, metalFX, wineEngine
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.debugMode = try c.decodeIfPresent(Bool.self, forKey: .debugMode) ?? false
        self.hudCorner = try c.decodeIfPresent(HUDCorner.self, forKey: .hudCorner) ?? .topRight
        self.defaultBackend = try c.decodeIfPresent(GraphicsBackend.self, forKey: .defaultBackend) ?? .dxmt
        self.autoSyncSteamLaunchOptions = try c.decodeIfPresent(Bool.self, forKey: .autoSyncSteamLaunchOptions) ?? true
        self.enableMetalHUD = try c.decodeIfPresent(Bool.self, forKey: .enableMetalHUD) ?? false
        self.appearance = try c.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .dark
        self.language = try c.decodeIfPresent(AppLanguage.self, forKey: .language) ?? .en
        self.fpsCap = try c.decodeIfPresent(FPSCap.self, forKey: .fpsCap) ?? .unlimited
        self.steamMode = try c.decodeIfPresent(SteamMode.self, forKey: .steamMode) ?? .desktop
        self.metalFX = try c.decodeIfPresent(MetalFXMode.self, forKey: .metalFX) ?? .off
        self.wineEngine = try c.decodeIfPresent(WineEngine.self, forKey: .wineEngine) ?? .msync
    }

    public static func environmentRequestsDebugMode(
        _ env: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        guard let raw = env["ALLOYPLAY_DEBUG"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return false
        }
        return raw == "1" || raw == "true" || raw == "yes" || raw == "on"
    }
}

public struct GameLaunchProfile: Codable, Sendable, Equatable, Identifiable {
    public let appID: Int
    public var backend: GraphicsBackend
    /// `nil` means follow Auto-Compat recommendation; `true`/`false` overrides it.
    public var forceDX11Override: Bool?
    /// `nil` means follow global Debug Mode; `true`/`false` overrides it.
    public var enableMetalHUDOverride: Bool?
    public var customLaunchArgs: String
    public var autoCompatEnabled: Bool

    public var id: Int { appID }

    public init(
        appID: Int,
        backend: GraphicsBackend = .dxmt,
        forceDX11Override: Bool? = nil,
        enableMetalHUDOverride: Bool? = nil,
        customLaunchArgs: String = "",
        autoCompatEnabled: Bool = true
    ) {
        self.appID = appID
        self.backend = backend
        self.forceDX11Override = forceDX11Override
        self.enableMetalHUDOverride = enableMetalHUDOverride
        self.customLaunchArgs = customLaunchArgs
        self.autoCompatEnabled = autoCompatEnabled
    }

    /// Computes the final command-line flags passed to the game, combining Auto-Compat + user overrides.
    public func resolvedLaunchArguments(compat: GameCompatibilityReport?) -> [String] {
        var args: [String] = []

        if autoCompatEnabled, let compat {
            for arg in compat.autoLaunchArguments {
                if arg.lowercased() == "-dx11", forceDX11Override == false {
                    continue
                }
                if !args.contains(arg) {
                    args.append(arg)
                }
            }
        }

        if forceDX11Override == true, !args.contains("-dx11") {
            args.append("-dx11")
        }

        let extraTokens = customLaunchArgs
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        for token in extraTokens where !args.contains(token) {
            args.append(token)
        }

        return args
    }

    public func resolvedMetalHUD(debugMode: Bool) -> Bool {
        enableMetalHUDOverride ?? debugMode
    }
}

/// Persists global AlloyPlay settings (including `debugMode`) and per-game launch profiles
/// under `~/Library/Application Support/AlloyPlay/`.
public struct GameProfileStore: Sendable {
    public let paths: AlloyPlayPaths

    public init(paths: AlloyPlayPaths = AlloyPlayPaths()) {
        self.paths = paths
    }

    public var settingsURL: URL {
        paths.baseDirectory.appendingPathComponent("settings.json", isDirectory: false)
    }

    public var profilesURL: URL {
        paths.baseDirectory.appendingPathComponent("game_profiles.json", isDirectory: false)
    }

    public func loadSettings(environment: [String: String] = ProcessInfo.processInfo.environment) -> AlloyPlaySettings {
        var settings: AlloyPlaySettings
        if let data = try? Data(contentsOf: settingsURL),
           let decoded = try? JSONDecoder().decode(AlloyPlaySettings.self, from: data) {
            settings = decoded
        } else {
            settings = AlloyPlaySettings()
        }

        if AlloyPlaySettings.environmentRequestsDebugMode(environment) {
            settings.debugMode = true
        }
        return settings
    }

    public func saveSettings(_ settings: AlloyPlaySettings) throws {
        try FileManager.default.createDirectory(at: paths.baseDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(settings)
        try data.write(to: settingsURL, options: .atomic)
    }

    public func loadProfiles() -> [Int: GameLaunchProfile] {
        guard let data = try? Data(contentsOf: profilesURL),
              let decoded = try? JSONDecoder().decode([GameLaunchProfile].self, from: data) else {
            return [:]
        }
        return Dictionary(uniqueKeysWithValues: decoded.map { ($0.appID, $0) })
    }

    public func profile(for appID: Int, compat: GameCompatibilityReport? = nil) -> GameLaunchProfile {
        if let existing = loadProfiles()[appID] {
            return existing
        }
        return GameLaunchProfile(
            appID: appID,
            backend: compat?.recommendedBackend ?? .dxmt
        )
    }

    public func saveProfile(_ profile: GameLaunchProfile) throws {
        var all = loadProfiles()
        all[profile.appID] = profile
        try FileManager.default.createDirectory(at: paths.baseDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let sorted = all.values.sorted { $0.appID < $1.appID }
        let data = try encoder.encode(sorted)
        try data.write(to: profilesURL, options: .atomic)
    }
}
