import Foundation

public enum GraphicsBackend: String, Codable, CaseIterable, Sendable {
    case dxmt
    case dxvk
    case d3dmetal
    case wined3d

    public var displayName: String {
        switch self {
        case .dxmt: return "DXMT (D3D10/11 -> Metal)"
        case .dxvk: return "DXVK + MoltenVK (D3D -> Vulkan -> Metal)"
        case .d3dmetal: return "Apple D3DMetal (External GPTK)"
        case .wined3d: return "WineD3D (Builtin Fallback)"
        }
    }
}

public struct LaunchOptions: Sendable, Equatable {
    public var backend: GraphicsBackend
    public var wineEngine: WineEngine
    public var enableMetalHUD: Bool
    public var enableEsync: Bool
    public var enableMsync: Bool
    public var fpsCap: Int?
    public var metalFXScale: Double?
    public var dxmtConfigFilePath: String?
    public var extraEnvironment: [String: String]

    public init(
        backend: GraphicsBackend = .dxmt,
        wineEngine: WineEngine = .msync,
        enableMetalHUD: Bool = false,
        enableEsync: Bool = false,
        enableMsync: Bool = true,
        fpsCap: Int? = nil,
        metalFXScale: Double? = nil,
        dxmtConfigFilePath: String? = nil,
        extraEnvironment: [String: String] = [:]
    ) {
        self.backend = backend
        self.wineEngine = wineEngine
        self.enableMetalHUD = enableMetalHUD
        self.enableEsync = enableEsync
        self.enableMsync = enableMsync
        self.fpsCap = fpsCap
        self.metalFXScale = metalFXScale
        self.dxmtConfigFilePath = dxmtConfigFilePath
        self.extraEnvironment = extraEnvironment
    }
}

public struct RuntimeEnvironmentBuilder: Sendable {
    public init() {}

    public func buildEnvironment(
        manifest: RuntimeManifest,
        prefixURL: URL,
        options: LaunchOptions,
        baseEnvironment: [String: String] = ProcessInfo.processInfo.environment,
        moltenVKICDPath: String? = nil,
        d3dMetalLibraryPath: String? = nil,
        shaderCachePath: String? = nil
    ) -> [String: String] {
        var env = baseEnvironment
        env["WINEPREFIX"] = prefixURL.path
        env["WINEARCH"] = "win64"

        let wineBinDir = manifest.wineBinDirectory.path
        if let existingPath = env["PATH"], !existingPath.isEmpty {
            env["PATH"] = "\(wineBinDir):\(existingPath)"
        } else {
            env["PATH"] = "\(wineBinDir):/usr/bin:/bin:/usr/sbin:/sbin"
        }

        // Ensure bundled Wine macOS dylibs (e.g. wswine.bundle/lib, Sikarugir Template Frameworks)
        // are always discoverable by dyld regardless of LC_RPATH layout.
        let wineLibDir = manifest.wineRootDirectory.appendingPathComponent("lib").path
        var dyldPaths: [String] = [wineLibDir]
        if let supportLib = manifest.wineSupportLibPath, !supportLib.isEmpty {
            dyldPaths.append(supportLib)
        }
        if let d3dMetalLibraryPath, !d3dMetalLibraryPath.isEmpty {
            dyldPaths.append(d3dMetalLibraryPath)
        }
        if let existingDYLD = env["DYLD_FALLBACK_LIBRARY_PATH"], !existingDYLD.isEmpty {
            dyldPaths.append(existingDYLD)
        }
        env["DYLD_FALLBACK_LIBRARY_PATH"] = dyldPaths.joined(separator: ":")
        if let supportLib = manifest.wineSupportLibPath, !supportLib.isEmpty {
            let existingFW = env["DYLD_FALLBACK_FRAMEWORK_PATH"] ?? ""
            env["DYLD_FALLBACK_FRAMEWORK_PATH"] = existingFW.isEmpty ? supportLib : "\(supportLib):\(existingFW)"
        }

        if options.enableMsync {
            env["WINEMSYNC"] = "1"
            env.removeValue(forKey: "WINEESYNC")
        } else if options.enableEsync {
            env["WINEESYNC"] = "1"
            env.removeValue(forKey: "WINEMSYNC")
        }

        if options.enableMetalHUD {
            env["MTL_HUD_ENABLED"] = "1"
        } else {
            env.removeValue(forKey: "MTL_HUD_ENABLED")
        }

        // Prevent noisy Wine debug spam unless user explicitly set WINEDEBUG.
        if env["WINEDEBUG"] == nil {
            env["WINEDEBUG"] = "-all"
        }

        // Unlock AVX/AVX2/FMA SIMD under Rosetta 2 (macOS 15+) and disable Metal validation overhead.
        if env["ROSETTA_ADVERTISE_AVX"] == nil {
            env["ROSETTA_ADVERTISE_AVX"] = "1"
        }
        env["MTL_SHADER_VALIDATION"] = "0"
        env["MTL_DEBUG_LAYER"] = "0"

        var dllOverrides: [String] = ["winemenubuilder.exe=d", "winedbg.exe=d"]

        switch options.backend {
        case .dxmt:
            if manifest.hasBundledDXMT {
                // Patched macOS Wine builds (e.g. wine-patched-11.22) ship matched DXMT as builtins.
                dllOverrides.append(contentsOf: [
                    "d3d10core=b",
                    "d3d11=b",
                    "dxgi=b",
                    "winemetal=b"
                ])
            } else {
                // External DXMT: winemetal loads as builtin (b) while d3d11/dxgi load from system32 (n).
                dllOverrides.append(contentsOf: [
                    "d3d10core=n",
                    "d3d11=n",
                    "dxgi=n",
                    "winemetal=b"
                ])
            }
            // Enable persistent Metal shader cache (keep experimental NVEXT/DLSS off by default to avoid
            // black screens in UE4/older DLSS SDKs where DXMT v0.80 rejects motion-vector formats).
            env.removeValue(forKey: "DXMT_ENABLE_NVEXT")
            env["DXMT_SHADER_CACHE"] = "1"
            env["DXMT_USE_DEFAULT_METAL_CACHE"] = "1"
            if let shaderCachePath, !shaderCachePath.isEmpty {
                env["DXMT_SHADER_CACHE_PATH"] = shaderCachePath
            }
            if let scale = options.metalFXScale, scale > 1.0 {
                env["DXMT_METALFX_SPATIAL_SWAPCHAIN"] = "1"
            } else {
                env.removeValue(forKey: "DXMT_METALFX_SPATIAL_SWAPCHAIN")
            }

            if let configFile = options.dxmtConfigFilePath, !configFile.isEmpty {
                env["DXMT_CONFIG_FILE"] = configFile
                env.removeValue(forKey: "DXMT_CONFIG")
            } else {
                var dxmtConfigParts: [String] = []
                if let fpsCap = options.fpsCap, fpsCap > 0 {
                    dxmtConfigParts.append("d3d11.preferredMaxFrameRate=\(fpsCap)")
                } else {
                    dxmtConfigParts.append("d3d11.preferredMaxFrameRate=0")
                }
                if let scale = options.metalFXScale, scale > 1.0 {
                    let formattedScale = Self.formatScaleFactor(scale)
                    dxmtConfigParts.append("d3d11.metalSpatialUpscaleFactor=\(formattedScale)")
                }
                if let existingConfig = env["DXMT_CONFIG"], !existingConfig.isEmpty {
                    env["DXMT_CONFIG"] = "\(existingConfig);\(dxmtConfigParts.joined(separator: ";"))"
                } else {
                    env["DXMT_CONFIG"] = dxmtConfigParts.joined(separator: ";")
                }
            }
            env["DXMT_ALLOW_CROSS_PROCESS_SWAPCHAIN"] = "1"
            env["MVK_CONFIG_LOG_LEVEL"] = "0"
            env["MVK_CONFIG_RESUME_LOST_DEVICE"] = "1"
            env["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"] = "0"
            env["MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS"] = "1"
            if let moltenVKICDPath {
                env["VK_ICD_FILENAMES"] = moltenVKICDPath
            }
        case .dxvk:
            dllOverrides.append(contentsOf: [
                "d3d9=n",
                "d3d10core=n",
                "d3d11=n",
                "dxgi=n"
            ])
            env["DXVK_ASYNC"] = "1"
            env["MVK_CONFIG_LOG_LEVEL"] = "0"
            env["MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS"] = "0"
            env["MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS"] = "1"
            if let moltenVKICDPath {
                env["VK_ICD_FILENAMES"] = moltenVKICDPath
            }
        case .d3dmetal:
            dllOverrides.append(contentsOf: [
                "d3d11=n",
                "d3d12=n",
                "dxgi=n"
            ])
            if let d3dMetalLibraryPath {
                let existingDYLD = env["DYLD_FALLBACK_LIBRARY_PATH"] ?? ""
                env["DYLD_FALLBACK_LIBRARY_PATH"] = existingDYLD.isEmpty
                    ? d3dMetalLibraryPath
                    : "\(d3dMetalLibraryPath):\(existingDYLD)"
            }
        case .wined3d:
            dllOverrides.append(contentsOf: [
                "d3d10core=b",
                "d3d11=b",
                "dxgi=b"
            ])
        }

        if let existingOverrides = env["WINEDLLOVERRIDES"], !existingOverrides.isEmpty {
            env["WINEDLLOVERRIDES"] = "\(existingOverrides);\(dllOverrides.joined(separator: ";"))"
        } else {
            env["WINEDLLOVERRIDES"] = dllOverrides.joined(separator: ";")
        }

        for (key, value) in options.extraEnvironment {
            env[key] = value
        }

        return env
    }

    public static func formatScaleFactor(_ scale: Double) -> String {
        let roundedTwo = (scale * 100).rounded() / 100
        if abs(roundedTwo * 10 - (roundedTwo * 10).rounded()) < 0.001 {
            return String(format: "%.1f", roundedTwo)
        }
        return String(format: "%.2f", roundedTwo)
    }

    /// Builds a `dxmt.conf` file that applies global game FPS cap, Metal 3.2 shader target,
    /// tessellation cap, and MetalFX upscaling while isolating Steam's Chromium UI
    /// (`steamwebhelper.exe` / `steam.exe`) to 1.0× scale and 30 FPS.
    public static func renderDXMTConfig(fpsCap: Int?, metalFXScale: Double?) -> String {
        let gameFPS = (fpsCap ?? 0) > 0 ? (fpsCap ?? 0) : 0
        let gameScale = (metalFXScale ?? 1.0) > 1.0 ? formatScaleFactor(metalFXScale!) : "1.0"
        let metalVersion = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 15 ? 320 : 310
        return """
        # Auto-generated by AlloyPlay
        dxmt.shaderMetalVersion = \(metalVersion)
        d3d11.maxTessFactor = 16
        d3d11.preferredMaxFrameRate = \(gameFPS)
        d3d11.metalSpatialUpscaleFactor = \(gameScale)

        [steamwebhelper.exe]
        d3d11.preferredMaxFrameRate = 30
        d3d11.metalSpatialUpscaleFactor = 1.0

        [steam.exe]
        d3d11.preferredMaxFrameRate = 30
        d3d11.metalSpatialUpscaleFactor = 1.0
        """
    }
}
