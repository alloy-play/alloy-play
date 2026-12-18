import Foundation

public struct PrefixMetadata: Codable, Sendable, Equatable {
    public let name: String
    public let createdAt: String
    public let defaultBackend: GraphicsBackend
    public let wineVersion: String

    public init(name: String, createdAt: String, defaultBackend: GraphicsBackend, wineVersion: String) {
        self.name = name
        self.createdAt = createdAt
        self.defaultBackend = defaultBackend
        self.wineVersion = wineVersion
    }
}

public struct PrefixManager: Sendable {
    private let paths: AlloyPlayPaths
    private let runner: WineProcessRunner

    public init(paths: AlloyPlayPaths = AlloyPlayPaths(), runner: WineProcessRunner? = nil) {
        self.paths = paths
        self.runner = runner ?? WineProcessRunner(paths: paths)
    }

    public func listPrefixes() -> [String] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: paths.prefixesDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return items
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent)
            .sorted()
    }

    public func initializePrefix(
        name: String = "default",
        backend: GraphicsBackend = .dxmt
    ) throws -> PrefixMetadata {
        let manifest = try runner.loadManifest()
        let fm = FileManager.default
        let prefixURL = paths.prefixDirectory(named: name)
        try fm.createDirectory(at: prefixURL, withIntermediateDirectories: true)

        // Initialize Windows directory layout and registry via wineboot --init
        // Disable Mono/Gecko interactive prompts during headless prefix initialization.
        let initOptions = LaunchOptions(
            backend: .wined3d,
            extraEnvironment: ["WINEDLLOVERRIDES": "winemenubuilder.exe=d;mscoree=d;mshtml=d"]
        )
        let bootResult = try runner.runWine(
            prefixName: name,
            arguments: ["wineboot", "--init"],
            options: initOptions,
            captureOutput: true
        )
        if bootResult.exitCode != 0 {
            throw AlloyPlayError.processFailed(
                executable: "wineboot",
                exitCode: bootResult.exitCode,
                stderr: bootResult.stderr
            )
        }

        // Wait for wineserver to flush registry cleanly before copying backend DLLs
        _ = try? runner.waitPrefix(prefixName: name)

        // Install backend DLLs into the prefix / Wine runtime
        try installBackend(backend, intoPrefix: prefixURL, manifest: manifest)

        let metadata = PrefixMetadata(
            name: name,
            createdAt: ISO8601DateFormatter().string(from: Date()),
            defaultBackend: backend,
            wineVersion: manifest.wineVersion
        )
        let data = try JSONEncoder().encode(metadata)
        try data.write(to: paths.prefixConfigURL(named: name), options: .atomic)
        return metadata
    }

    public func installBackend(_ backend: GraphicsBackend, intoPrefix prefixURL: URL, manifest: RuntimeManifest) throws {
        let fm = FileManager.default
        let system32 = prefixURL.appendingPathComponent("drive_c/windows/system32", isDirectory: true)
        let syswow64 = prefixURL.appendingPathComponent("drive_c/windows/syswow64", isDirectory: true)

        switch backend {
        case .dxmt:
            // If the Wine runtime already bundles cross-process-patched builtin DXMT (e.g. wine-patched-11.22),
            // keep both wine/lib/wine and system32/syswow64 untouched so Chromium/Steam cross-process swapchain works.
            if manifest.hasBundledDXMT {
                for dir in [system32, syswow64] {
                    for dll in ["d3d10core.dll", "d3d11.dll", "dxgi.dll", "winemetal.dll"] {
                        try? fm.removeItem(at: dir.appendingPathComponent(dll))
                    }
                }
                return
            }

            let dxmtRoot = URL(fileURLWithPath: manifest.dxmtRootPath, isDirectory: true)
            let x64Windows = findSubdirectory(named: "x86_64-windows", under: dxmtRoot)
            let i386Windows = findSubdirectory(named: "i386-windows", under: dxmtRoot)
            let x64Unix = findSubdirectory(named: "x86_64-unix", under: dxmtRoot)

            guard let x64Windows else {
                throw AlloyPlayError.backendFilesMissing("x86_64-windows not found under \(dxmtRoot.path)")
            }

            try copyDXMTAsNativePE(from: x64Windows, to: system32, excluding: ["winemetal.dll"], fileManager: fm)
            if let i386Windows, fm.fileExists(atPath: syswow64.path) {
                try copyDXMTAsNativePE(from: i386Windows, to: syswow64, excluding: ["winemetal.dll"], fileManager: fm)
            }

            // Install winemetal.dll + winemetal.so into Wine's builtin directories so Wine binds __wine_unix_call.
            if let wineX64Win = findSubdirectory(named: "x86_64-windows", under: manifest.wineRootDirectory) {
                let src = x64Windows.appendingPathComponent("winemetal.dll")
                if fm.fileExists(atPath: src.path) {
                    let dst = wineX64Win.appendingPathComponent("winemetal.dll")
                    try? fm.removeItem(at: dst)
                    try fm.copyItem(at: src, to: dst)
                }
            }
            if let i386Windows,
               let wineI386Win = findSubdirectory(named: "i386-windows", under: manifest.wineRootDirectory) {
                let src = i386Windows.appendingPathComponent("winemetal.dll")
                if fm.fileExists(atPath: src.path) {
                    let dst = wineI386Win.appendingPathComponent("winemetal.dll")
                    try? fm.removeItem(at: dst)
                    try fm.copyItem(at: src, to: dst)
                }
            }
            if let x64Unix,
               let wineUnixDir = findSubdirectory(named: "x86_64-unix", under: manifest.wineRootDirectory) {
                try copyMatchingFiles(from: x64Unix, to: wineUnixDir, fileExtension: "so", fileManager: fm)
            }

        case .dxvk:
            guard let dxvkRootPath = manifest.dxvkRootPath else {
                throw AlloyPlayError.backendFilesMissing("DXVK was skipped during bootstrap")
            }
            let dxvkRoot = URL(fileURLWithPath: dxvkRootPath, isDirectory: true)
            guard let x64Dir = findSubdirectory(named: "x64", under: dxvkRoot) else {
                throw AlloyPlayError.backendFilesMissing("x64 directory not found under \(dxvkRoot.path)")
            }
            try copyMatchingFiles(from: x64Dir, to: system32, fileExtension: "dll", fileManager: fm)
            if let x32Dir = findSubdirectory(named: "x32", under: dxvkRoot),
               fm.fileExists(atPath: syswow64.path) {
                try copyMatchingFiles(from: x32Dir, to: syswow64, fileExtension: "dll", fileManager: fm)
            }

        case .d3dmetal, .wined3d:
            break
        }
    }

    private func findSubdirectory(named name: String, under root: URL) -> URL? {
        let fm = FileManager.default
        let direct = root.appendingPathComponent(name, isDirectory: true)
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: direct.path, isDirectory: &isDir), isDir.boolValue {
            return direct
        }
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        for case let url as URL in enumerator {
            if url.lastPathComponent == name,
               (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                return url
            }
        }
        return nil
    }

    /// Copies DXMT Windows PE DLLs (`d3d11.dll`, `dxgi.dll`, `d3d10core.dll`) into `system32`/`syswow64`
    /// and clears Wine's 16-byte `"Wine builtin DLL"` DOS-stub marker so Wine 11 loads them via `native`
    /// overrides for games while keeping Wine's own builtin WineD3D intact for `AppDefaults` (e.g. Steam UI).
    /// `winemetal.dll` is excluded because it requires `__wine_unix_call` and must remain a Wine builtin.
    public static func clearWineBuiltinStubMarker(in data: Data) -> Data {
        let marker = Data("Wine builtin DLL".utf8)
        let replacement = Data("DXMT native  DLL".utf8)
        let headerWindow = min(data.count, 512)
        guard let range = data[..<headerWindow].range(of: marker) else {
            return data
        }
        var patched = data
        patched.replaceSubrange(range, with: replacement)
        return patched
    }

    private func copyDXMTAsNativePE(
        from sourceDir: URL,
        to destDir: URL,
        excluding: Set<String> = [],
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(at: destDir, withIntermediateDirectories: true)
        let contents = try fileManager.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: nil)
        for item in contents where item.pathExtension.lowercased() == "dll" {
            if excluding.contains(item.lastPathComponent.lowercased()) {
                continue
            }
            let target = destDir.appendingPathComponent(item.lastPathComponent)
            if fileManager.fileExists(atPath: target.path) {
                try fileManager.removeItem(at: target)
            }
            let raw = try Data(contentsOf: item)
            let nativeReady = Self.clearWineBuiltinStubMarker(in: raw)
            try nativeReady.write(to: target, options: .atomic)
        }
    }

    private func copyMatchingFiles(
        from sourceDir: URL,
        to destDir: URL,
        fileExtension: String,
        excluding: Set<String> = [],
        fileManager: FileManager
    ) throws {
        try fileManager.createDirectory(at: destDir, withIntermediateDirectories: true)
        let contents = try fileManager.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: nil)
        for item in contents where item.pathExtension.lowercased() == fileExtension.lowercased() {
            if excluding.contains(item.lastPathComponent.lowercased()) {
                continue
            }
            let target = destDir.appendingPathComponent(item.lastPathComponent)
            if fileManager.fileExists(atPath: target.path) {
                try fileManager.removeItem(at: target)
            }
            try fileManager.copyItem(at: item, to: target)
        }
    }
}
