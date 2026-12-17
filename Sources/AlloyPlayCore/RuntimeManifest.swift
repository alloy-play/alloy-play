import Foundation

public struct RuntimeManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let installedAt: String
    public let wineVersion: String
    public let dxmtVersion: String
    public let dxvkVersion: String?
    public let moltenVKVersion: String?
    public let wineBinaryPath: String
    public let wineserverBinaryPath: String
    public let dxmtRootPath: String
    public let dxvkRootPath: String?
    public let moltenVKRootPath: String?

    public init(
        schemaVersion: Int = 1,
        installedAt: String,
        wineVersion: String,
        dxmtVersion: String,
        dxvkVersion: String? = nil,
        moltenVKVersion: String? = nil,
        wineBinaryPath: String,
        wineserverBinaryPath: String,
        dxmtRootPath: String,
        dxvkRootPath: String? = nil,
        moltenVKRootPath: String? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.installedAt = installedAt
        self.wineVersion = wineVersion
        self.dxmtVersion = dxmtVersion
        self.dxvkVersion = dxvkVersion
        self.moltenVKVersion = moltenVKVersion
        self.wineBinaryPath = wineBinaryPath
        self.wineserverBinaryPath = wineserverBinaryPath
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
}
