import Foundation

public struct RuntimeManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let installedAt: String
    public let wineVersion: String
    public let wineSupportVersion: String?
    public let dxmtVersion: String
    public let dxvkVersion: String?
    public let moltenVKVersion: String?
    public let wineBinaryPath: String
    public let wineserverBinaryPath: String
    public let wineSupportLibPath: String?
    public let dxmtRootPath: String
    public let dxvkRootPath: String?
    public let moltenVKRootPath: String?

    public init(
        schemaVersion: Int = 1,
        installedAt: String,
        wineVersion: String,
        wineSupportVersion: String? = nil,
        dxmtVersion: String,
        dxvkVersion: String? = nil,
        moltenVKVersion: String? = nil,
        wineBinaryPath: String,
        wineserverBinaryPath: String,
        wineSupportLibPath: String? = nil,
        dxmtRootPath: String,
        dxvkRootPath: String? = nil,
        moltenVKRootPath: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.installedAt = installedAt
        self.wineVersion = wineVersion
        self.wineSupportVersion = wineSupportVersion
        self.dxmtVersion = dxmtVersion
        self.dxvkVersion = dxvkVersion
        self.moltenVKVersion = moltenVKVersion
        self.wineBinaryPath = wineBinaryPath
        self.wineserverBinaryPath = wineserverBinaryPath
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

    /// True when the installed Wine build bundles patched builtin DXMT (`winemetal.so` + `dxgi/d3d11`).
    public var hasBundledDXMT: Bool {
        let fm = FileManager.default
        let unixSO = wineRootDirectory.appendingPathComponent("lib/wine/x86_64-unix/winemetal.so")
        let winDLL = wineRootDirectory.appendingPathComponent("lib/wine/x86_64-windows/winemetal.dll")
        return fm.fileExists(atPath: unixSO.path) && fm.fileExists(atPath: winDLL.path)
    }
}
