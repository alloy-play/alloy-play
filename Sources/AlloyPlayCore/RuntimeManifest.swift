import Foundation

public struct RuntimeManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let installedAt: String
    public let wineVersion: String
    public let wineMSyncVersion: String?
    public let wineSupportVersion: String?
    public let dxmtVersion: String
    public let dxvkVersion: String?
    public let moltenVKVersion: String?
    public let wineBinaryPath: String
    public let wineserverBinaryPath: String
    public let wineMSyncBinaryPath: String?
    public let wineserverMSyncBinaryPath: String?
    public let wineSupportLibPath: String?
    public let dxmtRootPath: String
    public let dxvkRootPath: String?
    public let moltenVKRootPath: String?

    public init(
        schemaVersion: Int = 1,
        installedAt: String,
        wineVersion: String,
        wineMSyncVersion: String? = nil,
        wineSupportVersion: String? = nil,
        dxmtVersion: String,
        dxvkVersion: String? = nil,
        moltenVKVersion: String? = nil,
        wineBinaryPath: String,
        wineserverBinaryPath: String,
        wineMSyncBinaryPath: String? = nil,
        wineserverMSyncBinaryPath: String? = nil,
        wineSupportLibPath: String? = nil,
        dxmtRootPath: String,
        dxvkRootPath: String? = nil,
        moltenVKRootPath: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.installedAt = installedAt
        self.wineVersion = wineVersion
        self.wineMSyncVersion = wineMSyncVersion
        self.wineSupportVersion = wineSupportVersion
        self.dxmtVersion = dxmtVersion
        self.dxvkVersion = dxvkVersion
        self.moltenVKVersion = moltenVKVersion
        self.wineBinaryPath = wineBinaryPath
        self.wineserverBinaryPath = wineserverBinaryPath
        self.wineMSyncBinaryPath = wineMSyncBinaryPath
        self.wineserverMSyncBinaryPath = wineserverMSyncBinaryPath
        self.wineSupportLibPath = wineSupportLibPath
        self.dxmtRootPath = dxmtRootPath
        self.dxvkRootPath = dxvkRootPath
        self.moltenVKRootPath = moltenVKRootPath
    }

    public static func load(from url: URL) throws -> RuntimeManifest {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(RuntimeManifest.self, from: data)
    }

    public var wineBinDirectory: URL {
        URL(fileURLWithPath: wineBinaryPath).deletingLastPathComponent()
    }

    public var wineRootDirectory: URL {
        wineBinDirectory.deletingLastPathComponent()
    }

    public var hasMSyncEngine: Bool {
        guard let bin = wineMSyncBinaryPath, !bin.isEmpty else { return false }
        return FileManager.default.isExecutableFile(atPath: bin)
    }

    /// Returns a manifest view targeting the requested Wine engine (MSync Wiage 11.13 or Standard Wine 11.22).
    /// Falls back gracefully to the Standard Wine engine if the MSync engine has not been installed yet.
    public func resolved(for engine: WineEngine) -> RuntimeManifest {
        guard engine == .msync,
              let msyncBin = wineMSyncBinaryPath,
              !msyncBin.isEmpty,
              FileManager.default.isExecutableFile(atPath: msyncBin) else {
            return self
        }
        return RuntimeManifest(
            schemaVersion: schemaVersion,
            installedAt: installedAt,
            wineVersion: wineMSyncVersion ?? "wiage-11.13-msync",
            wineMSyncVersion: wineMSyncVersion,
            wineSupportVersion: wineSupportVersion,
            dxmtVersion: dxmtVersion,
            dxvkVersion: dxvkVersion,
            moltenVKVersion: moltenVKVersion,
            wineBinaryPath: msyncBin,
            wineserverBinaryPath: wineserverMSyncBinaryPath ?? wineserverBinaryPath,
            wineMSyncBinaryPath: wineMSyncBinaryPath,
            wineserverMSyncBinaryPath: wineserverMSyncBinaryPath,
            wineSupportLibPath: wineSupportLibPath,
            dxmtRootPath: dxmtRootPath,
            dxvkRootPath: dxvkRootPath,
            moltenVKRootPath: moltenVKRootPath
        )
    }

    /// True when the active Wine build bundles patched builtin DXMT `d3d11.dll` (>1.5 MB)
    /// alongside `winemetal.so`/`winemetal.dll` (e.g. `wine-patched-11.22`).
    /// Engines like Wiage ship vanilla WineD3D `d3d11.dll` (~392 KB) and use external DXMT v0.81 in `system32`.
    public var hasBundledDXMT: Bool {
        let fm = FileManager.default
        let unixSO = wineRootDirectory.appendingPathComponent("lib/wine/x86_64-unix/winemetal.so")
        let winDLL = wineRootDirectory.appendingPathComponent("lib/wine/x86_64-windows/winemetal.dll")
        let d3d11DLL = wineRootDirectory.appendingPathComponent("lib/wine/x86_64-windows/d3d11.dll")
        guard fm.fileExists(atPath: unixSO.path),
              fm.fileExists(atPath: winDLL.path),
              let d3d11Size = (try? d3d11DLL.resourceValues(forKeys: [.fileSizeKey]).fileSize) else {
            return false
        }
        return d3d11Size > 1_500_000
    }
}
