import CryptoKit
import Foundation

public enum BootstrapStage: String, Sendable {
    case resolvingCatalog
    case checkingInstalled
    case downloading
    case extracting
    case initializingPrefix
    case ready
}

public struct BootstrapProgress: Sendable, Equatable {
    public let stage: BootstrapStage
    public let component: String?
    public let message: String
    public let fractionCompleted: Double
    public let bytesDownloaded: Int64?
    public let totalBytes: Int64?

    public init(
        stage: BootstrapStage,
        component: String? = nil,
        message: String,
        fractionCompleted: Double,
        bytesDownloaded: Int64? = nil,
        totalBytes: Int64? = nil
    ) {
        self.stage = stage
        self.component = component
        self.message = message
        self.fractionCompleted = min(max(fractionCompleted, 0), 1)
        self.bytesDownloaded = bytesDownloaded
        self.totalBytes = totalBytes
    }
}

public struct BootstrapOptions: Sendable, Equatable {
    public var forceRedownload: Bool
    public var includeDXVK: Bool
    public var includeMoltenVK: Bool
    public var initializeDefaultPrefix: Bool
    public var defaultBackend: GraphicsBackend

    public init(
        forceRedownload: Bool = false,
        includeDXVK: Bool = true,
        includeMoltenVK: Bool = true,
        initializeDefaultPrefix: Bool = true,
        defaultBackend: GraphicsBackend = .dxmt
    ) {
        self.forceRedownload = forceRedownload
        self.includeDXVK = includeDXVK
        self.includeMoltenVK = includeMoltenVK
        self.initializeDefaultPrefix = initializeDefaultPrefix
        self.defaultBackend = defaultBackend
    }
}

public struct BootstrapResult: Sendable, Equatable {
    public let manifest: RuntimeManifest
    public let catalogSource: CatalogSource
    public let downloadedComponents: [String]
    public let prefixInitializedNow: Bool
}

public enum BootstrapError: LocalizedError, Sendable {
    case downloadFailed(component: String, underlying: String)
    case checksumMismatch(component: String, expected: String, actual: String)
    case extractionFailed(component: String, exitCode: Int32, stderr: String)
    case wineBinaryMissingAfterExtract(URL)

    public var errorDescription: String? {
        switch self {
        case .downloadFailed(let component, let underlying):
            return "Failed to fetch '\(component)' from CDN: \(underlying)"
        case .checksumMismatch(let component, let expected, let actual):
            return "SHA-256 mismatch for '\(component)': expected \(expected), got \(actual)"
        case .extractionFailed(let component, let code, let stderr):
            return "Failed to extract '\(component)' (exit \(code)): \(stderr)"
        case .wineBinaryMissingAfterExtract(let dir):
            return "Could not locate bin/wine inside \(dir.path)"
        }
    }
}

public struct RuntimeBootstrapper: Sendable {
    private let paths: AlloyPlayPaths
    private let catalogClient: RuntimeCatalogClient

    public init(
        paths: AlloyPlayPaths = AlloyPlayPaths(),
        catalogClient: RuntimeCatalogClient = RuntimeCatalogClient()
    ) {
        self.paths = paths
        self.catalogClient = catalogClient
    }

    public func ensureReady(
        options: BootstrapOptions = BootstrapOptions(),
        onProgress: (@Sendable (BootstrapProgress) -> Void)? = nil
    ) async throws -> BootstrapResult {
        let fm = FileManager.default
        try fm.createDirectory(at: paths.runtimeDirectory, withIntermediateDirectories: true)
        let downloadsDir = paths.runtimeDirectory.appendingPathComponent(".downloads", isDirectory: true)
        try fm.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

        onProgress?(BootstrapProgress(
            stage: .resolvingCatalog,
            message: "Fetching runtime catalog from CDN...",
            fractionCompleted: 0.02
        ))

        let resolution = await catalogClient.resolveCatalog()
        let catalog = resolution.catalog
        let existingManifest = try? RuntimeManifest.load(from: paths.manifestURL)

        onProgress?(BootstrapProgress(
            stage: .checkingInstalled,
            message: "Checking installed runtime components...",
            fractionCompleted: 0.05
        ))

        struct PlannedInstall {
            let id: String
            let label: String
            let artifact: CatalogArtifact
            let targetDir: URL
            let installedVersion: String?
            let weight: Double
        }

        var plan: [PlannedInstall] = [
            PlannedInstall(
                id: "wine",
                label: "Wine WoW64 (\(catalog.components.wine.version))",
                artifact: catalog.components.wine,
                targetDir: paths.runtimeDirectory.appendingPathComponent("wine", isDirectory: true),
                installedVersion: existingManifest?.wineVersion,
                weight: 0.35
            )
        ]

        if let wineMSync = catalog.components.wineMSync {
            plan.append(PlannedInstall(
                id: "wine-msync",
                label: "Wine MSync Engine (\(wineMSync.version))",
                artifact: wineMSync,
                targetDir: paths.runtimeDirectory.appendingPathComponent("wine-msync", isDirectory: true),
                installedVersion: existingManifest?.wineMSyncVersion,
                weight: 0.25
            ))
        }

        if let wineSupport = catalog.components.wineSupport {
            plan.append(PlannedInstall(
                id: "wine-support",
                label: "macOS Wine Frameworks (\(wineSupport.version))",
                artifact: wineSupport,
                targetDir: paths.runtimeDirectory.appendingPathComponent("wine-support", isDirectory: true),
                installedVersion: existingManifest?.wineSupportVersion,
                weight: 0.20
            ))
        }

        plan.append(PlannedInstall(
            id: "dxmt",
            label: "DXMT Metal Backend (\(catalog.components.dxmt.version))",
            artifact: catalog.components.dxmt,
            targetDir: paths.runtimeDirectory.appendingPathComponent("dxmt", isDirectory: true),
            installedVersion: existingManifest?.dxmtVersion,
            weight: 0.10
        ))

        if options.includeDXVK, let dxvk = catalog.components.dxvk {
            plan.append(PlannedInstall(
                id: "dxvk",
                label: "DXVK-macOS (\(dxvk.version))",
                artifact: dxvk,
                targetDir: paths.runtimeDirectory.appendingPathComponent("dxvk", isDirectory: true),
                installedVersion: existingManifest?.dxvkVersion,
                weight: 0.08
            ))
        }

        if options.includeMoltenVK, let mvk = catalog.components.moltenvk {
            plan.append(PlannedInstall(
                id: "moltenvk",
                label: "MoltenVK (\(mvk.version))",
                artifact: mvk,
                targetDir: paths.runtimeDirectory.appendingPathComponent("moltenvk", isDirectory: true),
                installedVersion: existingManifest?.moltenVKVersion,
                weight: 0.12
            ))
        }

        var downloadedComponents: [String] = []
        var progressCursor = 0.05

        for item in plan {
            let alreadyInstalled = !options.forceRedownload
                && item.installedVersion == item.artifact.version
                && directoryHasContents(item.targetDir, fileManager: fm)

            if alreadyInstalled {
                progressCursor += item.weight
                onProgress?(BootstrapProgress(
                    stage: .checkingInstalled,
                    component: item.id,
                    message: "\(item.label) already up to date",
                    fractionCompleted: progressCursor
                ))
                continue
            }

            let archiveFile = downloadsDir.appendingPathComponent("\(item.id)-\(item.artifact.version).\(item.artifact.archiveFormat.rawValue)")
            let downloadStart = progressCursor
            let downloadShare = item.weight * 0.8

            try await downloadWithMirrors(
                component: item.id,
                label: item.label,
                artifact: item.artifact,
                destination: archiveFile,
                onChunk: { downloaded, expected in
                    let subFraction: Double
                    if let expected, expected > 0 {
                        subFraction = min(Double(downloaded) / Double(expected), 1.0)
                    } else {
                        subFraction = 0.5
                    }
                    onProgress?(BootstrapProgress(
                        stage: .downloading,
                        component: item.id,
                        message: "Downloading \(item.label)...",
                        fractionCompleted: downloadStart + downloadShare * subFraction,
                        bytesDownloaded: downloaded,
                        totalBytes: expected
                    ))
                }
            )

            onProgress?(BootstrapProgress(
                stage: .extracting,
                component: item.id,
                message: "Extracting \(item.label)...",
                fractionCompleted: downloadStart + downloadShare
            ))

            try extractArchive(
                component: item.id,
                archiveURL: archiveFile,
                format: item.artifact.archiveFormat,
                destinationDir: item.targetDir
            )

            // Remove archive after successful extraction to keep disk usage lean
            try? fm.removeItem(at: archiveFile)

            downloadedComponents.append(item.id)
            progressCursor += item.weight
        }

        if !downloadedComponents.isEmpty {
            clearQuarantine(at: paths.runtimeDirectory)
        }

        let wineDir = paths.runtimeDirectory.appendingPathComponent("wine", isDirectory: true)
        guard let wineBinary = findBinary(named: "wine", under: wineDir)
            ?? findBinary(named: "wine64", under: wineDir) else {
            throw BootstrapError.wineBinaryMissingAfterExtract(wineDir)
        }
        let wineserverBinary = findBinary(named: "wineserver", under: wineDir)?.path ?? ""

        // Keep DXMT's winemetal.so/dll synced ONLY if Wine doesn't already bundle its own patched winemetal.
        let wineRoot = wineBinary.deletingLastPathComponent().deletingLastPathComponent()
        let dxmtDir = paths.runtimeDirectory.appendingPathComponent("dxmt", isDirectory: true)
        let bundledWinemetal = wineRoot.appendingPathComponent("lib/wine/x86_64-unix/winemetal.so")
        if !fm.fileExists(atPath: bundledWinemetal.path) {
            syncDXMTUnixModule(dxmtRoot: dxmtDir, wineRoot: wineRoot)
        }

        // Locate optional MSync Wine engine (Wiage 11.13 + CrossOver 26.2 Rosetta + real MSync) and sync DXMT v0.81 winemetal.
        let wineMSyncDir = paths.runtimeDirectory.appendingPathComponent("wine-msync", isDirectory: true)
        let wineMSyncBinary = findBinary(named: "wine", under: wineMSyncDir)
            ?? findBinary(named: "wine64", under: wineMSyncDir)
        let wineserverMSyncBinary = findBinary(named: "wineserver", under: wineMSyncDir)?.path
        if let wineMSyncBinary {
            let msyncRoot = wineMSyncBinary.deletingLastPathComponent().deletingLastPathComponent()
            syncDXMTUnixModule(dxmtRoot: dxmtDir, wineRoot: msyncRoot)
        }

        // Download open-source single-process steamwebhelper wrapper (~91 KB) used by Wiage MSync
        // so Steam Desktop UI renders crisply without cross-process CEF present errors.
        if let wrapperArtifact = catalog.components.steamWebHelperWrapper {
            let wrapperDest = paths.steamWebHelperWrapperURL
            if options.forceRedownload || !fm.fileExists(atPath: wrapperDest.path) {
                let wrapperDir = wrapperDest.deletingLastPathComponent()
                try? fm.createDirectory(at: wrapperDir, withIntermediateDirectories: true)
                let tmpWrapper = downloadsDir.appendingPathComponent("steamwebhelper-wrapper-\(wrapperArtifact.version).exe")
                if (try? await downloadWithMirrors(
                    component: "steamwebhelper-wrapper",
                    label: "Steam UI Single-Process Wrapper (\(wrapperArtifact.version))",
                    artifact: wrapperArtifact,
                    destination: tmpWrapper,
                    onChunk: { _, _ in }
                )) != nil {
                    try? fm.removeItem(at: wrapperDest)
                    try? fm.moveItem(at: tmpWrapper, to: wrapperDest)
                    downloadedComponents.append("steamwebhelper-wrapper")
                }
            }
        }

        let supportDir = paths.runtimeDirectory.appendingPathComponent("wine-support", isDirectory: true)
        let supportLibPath = catalog.components.wineSupport != nil
            ? findSupportLibDirectory(under: supportDir)?.path
            : nil

        let manifest = RuntimeManifest(
            schemaVersion: 1,
            installedAt: ISO8601DateFormatter().string(from: Date()),
            wineVersion: catalog.components.wine.version,
            wineMSyncVersion: wineMSyncBinary != nil ? (catalog.components.wineMSync?.version ?? "wiage-11.13-msync") : nil,
            wineSupportVersion: catalog.components.wineSupport?.version,
            dxmtVersion: catalog.components.dxmt.version,
            dxvkVersion: options.includeDXVK ? catalog.components.dxvk?.version : nil,
            moltenVKVersion: options.includeMoltenVK ? catalog.components.moltenvk?.version : nil,
            wineBinaryPath: wineBinary.path,
            wineserverBinaryPath: wineserverBinary,
            wineMSyncBinaryPath: wineMSyncBinary?.path,
            wineserverMSyncBinaryPath: wineserverMSyncBinary,
            wineSupportLibPath: supportLibPath,
            dxmtRootPath: dxmtDir.path,
            dxvkRootPath: options.includeDXVK ? paths.runtimeDirectory.appendingPathComponent("dxvk", isDirectory: true).path : nil,
            moltenVKRootPath: options.includeMoltenVK ? paths.runtimeDirectory.appendingPathComponent("moltenvk", isDirectory: true).path : nil
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let manifestData = try encoder.encode(manifest)
        try manifestData.write(to: paths.manifestURL, options: .atomic)

        var prefixInitializedNow = false
        if options.initializeDefaultPrefix {
            let defaultDriveC = paths.prefixDirectory(named: "default").appendingPathComponent("drive_c")
            if !fm.fileExists(atPath: defaultDriveC.path) {
                onProgress?(BootstrapProgress(
                    stage: .initializingPrefix,
                    component: "prefix",
                    message: "Initializing Wine prefix with \(options.defaultBackend.rawValue.uppercased())...",
                    fractionCompleted: 0.94
                ))
                let prefixManager = PrefixManager(paths: paths)
                _ = try prefixManager.initializePrefix(name: "default", backend: options.defaultBackend)
                prefixInitializedNow = true
            }
        }

        onProgress?(BootstrapProgress(
            stage: .ready,
            message: "AlloyPlay runtime is ready",
            fractionCompleted: 1.0
        ))

        return BootstrapResult(
            manifest: manifest,
            catalogSource: resolution.source,
            downloadedComponents: downloadedComponents,
            prefixInitializedNow: prefixInitializedNow
        )
    }

    public static func verifySHA256(of fileURL: URL, expectedHex: String) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1_048_576)
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return actual.lowercased() == expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func downloadWithMirrors(
        component: String,
        label: String,
        artifact: CatalogArtifact,
        destination: URL,
        onChunk: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws {
        var lastError = "No CDN URLs available"
        for candidateURL in artifact.candidateURLs {
            do {
                try await streamDownload(
                    component: component,
                    from: candidateURL,
                    to: destination,
                    expectedSHA256: artifact.sha256,
                    onChunk: onChunk
                )
                return
            } catch {
                lastError = "\(candidateURL.absoluteString): \(error.localizedDescription)"
            }
        }
        throw BootstrapError.downloadFailed(component: label, underlying: lastError)
    }

    private func streamDownload(
        component: String,
        from url: URL,
        to destination: URL,
        expectedSHA256: String?,
        onChunk: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 300)
        request.setValue("AlloyPlay/0.1 (macOS; Apple Silicon)", forHTTPHeaderField: "User-Agent")

        let (tempURL, response) = try await DownloadSessionRunner.download(request: request, onProgress: onChunk)

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? FileManager.default.removeItem(at: tempURL)
            throw BootstrapError.downloadFailed(component: component, underlying: "HTTP \(http.statusCode)")
        }

        if let expectedSHA256, !expectedSHA256.isEmpty {
            let matches = try Self.verifySHA256(of: tempURL, expectedHex: expectedSHA256)
            if !matches {
                try? FileManager.default.removeItem(at: tempURL)
                throw BootstrapError.checksumMismatch(component: component, expected: expectedSHA256, actual: "mismatch")
            }
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.moveItem(at: tempURL, to: destination)
    }

    private func extractArchive(
        component: String,
        archiveURL: URL,
        format: ArchiveFormat,
        destinationDir: URL
    ) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destinationDir.path) {
            try fm.removeItem(at: destinationDir)
        }
        try fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)

        let process = Process()
        switch format {
        case .tarGZ:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            process.arguments = ["-xzf", archiveURL.path, "-C", destinationDir.path]
        case .tarXZ, .tar:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            process.arguments = ["-xf", archiveURL.path, "-C", destinationDir.path]
        case .zip:
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-xk", archiveURL.path, destinationDir.path]
        case .exe:
            let target = destinationDir.appendingPathComponent(archiveURL.lastPathComponent)
            try fm.copyItem(at: archiveURL, to: target)
            return
        }

        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        try process.run()
        let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errText = String(data: stderrData, encoding: .utf8) ?? ""
            throw BootstrapError.extractionFailed(component: component, exitCode: process.terminationStatus, stderr: errText)
        }
    }

    private func clearQuarantine(at directory: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-dr", "com.apple.quarantine", directory.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()
    }

    private func directoryHasContents(_ dir: URL, fileManager: FileManager) -> Bool {
        guard let items = try? fileManager.contentsOfDirectory(atPath: dir.path) else { return false }
        return !items.isEmpty
    }

    private func findBinary(named name: String, under root: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in enumerator {
            if url.lastPathComponent == name,
               url.deletingLastPathComponent().lastPathComponent == "bin",
               fm.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private func findSupportLibDirectory(under root: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in enumerator {
            if url.lastPathComponent == "libinotify.0.dylib" || url.lastPathComponent == "libMoltenVK.dylib" {
                return url.deletingLastPathComponent()
            }
        }
        return nil
    }

    private func syncDXMTUnixModule(dxmtRoot: URL, wineRoot: URL) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: dxmtRoot, includingPropertiesForKeys: nil) else { return }
        var unixSO: URL?
        var x64WinMetal: URL?
        var i386WinMetal: URL?

        for case let url as URL in enumerator {
            let parent = url.deletingLastPathComponent().lastPathComponent
            if url.lastPathComponent == "winemetal.so" && parent == "x86_64-unix" {
                unixSO = url
            } else if url.lastPathComponent == "winemetal.dll" && parent == "x86_64-windows" {
                x64WinMetal = url
            } else if url.lastPathComponent == "winemetal.dll" && parent == "i386-windows" {
                i386WinMetal = url
            }
        }

        let copies: [(URL?, String, String)] = [
            (unixSO, "lib/wine/x86_64-unix", "winemetal.so"),
            (x64WinMetal, "lib/wine/x86_64-windows", "winemetal.dll"),
            (i386WinMetal, "lib/wine/i386-windows", "winemetal.dll")
        ]
        for (src, relDir, fileName) in copies {
            guard let src else { continue }
            let targetDir = wineRoot.appendingPathComponent(relDir, isDirectory: true)
            guard fm.fileExists(atPath: targetDir.path) else { continue }
            let target = targetDir.appendingPathComponent(fileName)
            try? fm.removeItem(at: target)
            try? fm.copyItem(at: src, to: target)
        }
    }
}

final class DownloadSessionRunner: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int64, Int64?) -> Void
    private let lock = NSLock()
    private var lastReportedBytes: Int64 = 0
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var stagedFileURL: URL?

    private init(onProgress: @escaping @Sendable (Int64, Int64?) -> Void) {
        self.onProgress = onProgress
    }

    static func download(
        request: URLRequest,
        onProgress: @escaping @Sendable (Int64, Int64?) -> Void
    ) async throws -> (URL, URLResponse) {
        let runner = DownloadSessionRunner(onProgress: onProgress)
        let session = URLSession(configuration: .default, delegate: runner, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        return try await withCheckedThrowingContinuation { continuation in
            runner.lock.withLock {
                runner.continuation = continuation
            }
            let task = session.downloadTask(with: request)
            task.resume()
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : nil
        let shouldReport: Bool = lock.withLock {
            let isDone = expected != nil && totalBytesWritten >= expected!
            if isDone || totalBytesWritten - lastReportedBytes >= 2_097_152 {
                lastReportedBytes = totalBytesWritten
                return true
            }
            return false
        }
        if shouldReport {
            onProgress(totalBytesWritten, expected)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // Move out of URLSession's ephemeral temp location immediately before returning from this callback.
        let fm = FileManager.default
        let staged = fm.temporaryDirectory.appendingPathComponent("alloyplay-dl-\(UUID().uuidString)")
        do {
            try fm.moveItem(at: location, to: staged)
            lock.withLock { stagedFileURL = staged }
        } catch {
            let cont = lock.withLock { () -> CheckedContinuation<(URL, URLResponse), Error>? in
                let c = continuation
                continuation = nil
                return c
            }
            cont?.resume(throwing: error)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (cont, fileURL) = lock.withLock { () -> (CheckedContinuation<(URL, URLResponse), Error>?, URL?) in
            let c = continuation
            continuation = nil
            return (c, stagedFileURL)
        }
        guard let cont else { return }

        if let error {
            if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
            cont.resume(throwing: error)
            return
        }

        guard let fileURL, let response = task.response else {
            cont.resume(throwing: BootstrapError.downloadFailed(component: "artifact", underlying: "Missing downloaded file or response"))
            return
        }
        cont.resume(returning: (fileURL, response))
    }
}
