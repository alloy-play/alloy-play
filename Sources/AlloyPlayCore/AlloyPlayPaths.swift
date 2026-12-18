import Foundation

public struct AlloyPlayPaths: Sendable {
    public let baseDirectory: URL

    public init(baseDirectory: URL? = nil, environment: [String: String] = ProcessInfo.processInfo.environment) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else if let override = environment["ALLOYPLAY_HOME"], !override.isEmpty {
            self.baseDirectory = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.baseDirectory = appSupport.appendingPathComponent("AlloyPlay", isDirectory: true)
        }
    }

    public var runtimeDirectory: URL {
        baseDirectory.appendingPathComponent("runtime", isDirectory: true)
    }

    public var manifestURL: URL {
        runtimeDirectory.appendingPathComponent("manifest.json", isDirectory: false)
    }

    public var prefixesDirectory: URL {
        baseDirectory.appendingPathComponent("prefixes", isDirectory: true)
    }

    public var shaderCacheDirectory: URL {
        baseDirectory.appendingPathComponent("cache/dxmt-shaders", isDirectory: true)
    }

    public var steamWebHelperWrapperURL: URL {
        runtimeDirectory
            .appendingPathComponent("steamwebhelper-wrapper", isDirectory: true)
            .appendingPathComponent("steamwebhelper-wrapper.exe", isDirectory: false)
    }

    public func prefixDirectory(named name: String) -> URL {
        prefixesDirectory.appendingPathComponent(name, isDirectory: true)
    }

    public func prefixConfigURL(named name: String) -> URL {
        prefixDirectory(named: name).appendingPathComponent("alloyplay-prefix.json", isDirectory: false)
    }

    public static func detectLocalD3DMetalLibrary(fileManager: FileManager = .default) -> URL? {
        let candidates = [
            "/Library/Application Support/Apple/Game Porting Toolkit/lib/external/D3DMetal.framework",
            "/usr/local/lib/external/D3DMetal.framework",
            "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/lib64/apple_gptk/external/D3DMetal.framework",
            "/Applications/Whisky.app/Contents/Resources/Libraries/Wine/lib/external/D3DMetal.framework"
        ]
        for path in candidates where fileManager.fileExists(atPath: path) {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return nil
    }
}
