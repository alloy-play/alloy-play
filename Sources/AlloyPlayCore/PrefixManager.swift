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
            // If the Wine runtime bundles builtin DXMT (e.g. wine-patched-11.22 with v0.80),
            // upgrade its builtin DXMT binaries in-place when a newer DXMT (e.g. v0.81 with Metal 3.2
            // Residency Sets & maxTessFactor) is present in runtime/dxmt, and keep system32 clean.
            if manifest.hasBundledDXMT {
                syncUpdatedDXMTIntoWine(manifest: manifest)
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

            try copyMatchingFiles(from: x64Windows, to: system32, fileExtension: "dll", excluding: ["winemetal.dll"], fileManager: fm)
            if let i386Windows, fm.fileExists(atPath: syswow64.path) {
                try copyMatchingFiles(from: i386Windows, to: syswow64, fileExtension: "dll", excluding: ["winemetal.dll"], fileManager: fm)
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

    /// Overlays a newer downloaded DXMT runtime (e.g. `v0.81` with Metal 3.2 Residency Sets,
    /// Heaps, NVEXT/DLSS-to-MetalFX Temporal, and `d3d11.maxTessFactor`) into a Wine build
    /// that ships an older bundled DXMT (`v0.80`). Recorded via `.alloyplay-dxmt-version` so
    /// copying runs only once per DXMT version.
    @discardableResult
    public func syncUpdatedDXMTIntoWine(manifest: RuntimeManifest) -> Bool {
        let fm = FileManager.default
        let wineLibWine = manifest.wineRootDirectory.appendingPathComponent("lib/wine", isDirectory: true)
        let markerURL = wineLibWine.appendingPathComponent(".alloyplay-dxmt-version", isDirectory: false)
        let targetVersion = manifest.dxmtVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetVersion.isEmpty else { return false }

        if let existing = try? String(contentsOf: markerURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           existing == targetVersion {
            return false
        }

        let dxmtRoot = URL(fileURLWithPath: manifest.dxmtRootPath, isDirectory: true)
        guard let srcUnix = findSubdirectory(named: "x86_64-unix", under: dxmtRoot),
              let srcX64 = findSubdirectory(named: "x86_64-windows", under: dxmtRoot),
              fm.fileExists(atPath: srcUnix.appendingPathComponent("winemetal.so").path),
              fm.fileExists(atPath: srcX64.appendingPathComponent("d3d11.dll").path) else {
            return false
        }

        let dstUnix = wineLibWine.appendingPathComponent("x86_64-unix", isDirectory: true)
        let dstX64 = wineLibWine.appendingPathComponent("x86_64-windows", isDirectory: true)
        let dstI386 = wineLibWine.appendingPathComponent("i386-windows", isDirectory: true)

        guard fm.fileExists(atPath: dstUnix.path), fm.fileExists(atPath: dstX64.path) else {
            return false
        }

        do {
            try copyMatchingFiles(from: srcUnix, to: dstUnix, fileExtension: "so", fileManager: fm)
            try copyMatchingFiles(from: srcX64, to: dstX64, fileExtension: "dll", fileManager: fm)
            if let srcI386 = findSubdirectory(named: "i386-windows", under: dxmtRoot),
               fm.fileExists(atPath: dstI386.path) {
                try copyMatchingFiles(from: srcI386, to: dstI386, fileExtension: "dll", fileManager: fm)
            }
            try (targetVersion + "\n").write(to: markerURL, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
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
