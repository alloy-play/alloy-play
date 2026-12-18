import Foundation

public enum AlloyPlayError: LocalizedError, Sendable {
    case runtimeNotInstalled(URL)
    case wineBinaryNotFound(String)
    case prefixNotInitialized(String)
    case processFailed(executable: String, exitCode: Int32, stderr: String)
    case backendFilesMissing(String)

    public var errorDescription: String? {
        switch self {
        case .runtimeNotInstalled(let url):
            return "Runtime manifest not found at \(url.path). Run `./scripts/bootstrap_runtime.sh` first."
        case .wineBinaryNotFound(let path):
            return "Wine executable not found at \(path)."
        case .prefixNotInitialized(let name):
            return "Prefix '\(name)' is not initialized. Run `alloyplay prefix init \(name)` first."
        case .processFailed(let executable, let exitCode, let stderr):
            let tail = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return "Process '\(executable)' exited with status \(exitCode)\(tail.isEmpty ? "" : ": \(tail)")"
        case .backendFilesMissing(let message):
            return "Graphics backend files missing: \(message)"
        }
    }
}

public struct ProcessResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
}

public struct WineProcessRunner: Sendable {
    private let paths: AlloyPlayPaths
    private let envBuilder: RuntimeEnvironmentBuilder

    public init(paths: AlloyPlayPaths = AlloyPlayPaths(), envBuilder: RuntimeEnvironmentBuilder = RuntimeEnvironmentBuilder()) {
        self.paths = paths
        self.envBuilder = envBuilder
    }

    public func loadManifest() throws -> RuntimeManifest {
        guard FileManager.default.fileExists(atPath: paths.manifestURL.path) else {
            throw AlloyPlayError.runtimeNotInstalled(paths.manifestURL)
        }
        return try RuntimeManifest.load(from: paths.manifestURL)
    }

    public func runWine(
        prefixName: String = "default",
        arguments: [String],
        options: LaunchOptions = LaunchOptions(),
        workingDirectory: URL? = nil,
        captureOutput: Bool = true
    ) throws -> ProcessResult {
        let manifest = try loadManifest().resolved(for: options.wineEngine)
        guard FileManager.default.isExecutableFile(atPath: manifest.wineBinaryPath) else {
            throw AlloyPlayError.wineBinaryNotFound(manifest.wineBinaryPath)
        }

        let prefixURL = paths.prefixDirectory(named: prefixName)
        let moltenVKICD = findMoltenVKICD(manifest: manifest)
        let d3dMetalDir = AlloyPlayPaths.detectLocalD3DMetalLibrary()?.deletingLastPathComponent().path
        let shaderCacheURL = paths.shaderCacheDirectory
        try? FileManager.default.createDirectory(at: shaderCacheURL, withIntermediateDirectories: true)

        let environment = envBuilder.buildEnvironment(
            manifest: manifest,
            prefixURL: prefixURL,
            options: options,
            moltenVKICDPath: moltenVKICD,
            d3dMetalLibraryPath: d3dMetalDir,
            shaderCachePath: shaderCacheURL.path
        )

        return try execute(
            executablePath: manifest.wineBinaryPath,
            arguments: arguments,
            environment: environment,
            workingDirectory: workingDirectory,
            captureOutput: captureOutput
        )
    }

    /// Spawns a Wine process asynchronously (for GUI apps such as Steam Client `-gamepadui`)
    /// without blocking the caller, returning the live Process handle.
    @discardableResult
    public func spawnWine(
        prefixName: String = "default",
        arguments: [String],
        options: LaunchOptions = LaunchOptions(),
        workingDirectory: URL? = nil
    ) throws -> Process {
        let manifest = try loadManifest().resolved(for: options.wineEngine)
        guard FileManager.default.isExecutableFile(atPath: manifest.wineBinaryPath) else {
            throw AlloyPlayError.wineBinaryNotFound(manifest.wineBinaryPath)
        }

        let prefixURL = paths.prefixDirectory(named: prefixName)
        let moltenVKICD = findMoltenVKICD(manifest: manifest)
        let d3dMetalDir = AlloyPlayPaths.detectLocalD3DMetalLibrary()?.deletingLastPathComponent().path
        let shaderCacheURL = paths.shaderCacheDirectory
        try? FileManager.default.createDirectory(at: shaderCacheURL, withIntermediateDirectories: true)

        let environment = envBuilder.buildEnvironment(
            manifest: manifest,
            prefixURL: prefixURL,
            options: options,
            moltenVKICDPath: moltenVKICD,
            d3dMetalLibraryPath: d3dMetalDir,
            shaderCachePath: shaderCacheURL.path
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: manifest.wineBinaryPath)
        process.arguments = arguments
        process.environment = environment
        process.qualityOfService = .userInteractive
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }
        try process.run()
        return process
    }

    public func killPrefix(prefixName: String = "default") throws -> ProcessResult {
        let baseManifest = try loadManifest()
        let prefixURL = paths.prefixDirectory(named: prefixName)

        // Terminate wineserver for both installed engines (MSync & Standard) so switching engines is always clean.
        var servers: [(RuntimeManifest, String)] = []
        var seen: Set<String> = []
        for engine in [WineEngine.msync, WineEngine.standard] {
            let resolved = baseManifest.resolved(for: engine)
            let srv = resolved.wineserverBinaryPath
            if !srv.isEmpty, FileManager.default.isExecutableFile(atPath: srv), !seen.contains(srv) {
                seen.insert(srv)
                servers.append((resolved, srv))
            }
        }
        guard !servers.isEmpty else {
            throw AlloyPlayError.wineBinaryNotFound(baseManifest.wineserverBinaryPath)
        }

        var lastResult = ProcessResult(exitCode: 0, stdout: "", stderr: "")
        for (manifest, srv) in servers {
            let environment = envBuilder.buildEnvironment(
                manifest: manifest,
                prefixURL: prefixURL,
                options: LaunchOptions()
            )
            lastResult = try execute(
                executablePath: srv,
                arguments: ["-k"],
                environment: environment,
                workingDirectory: nil,
                captureOutput: true
            )
        }
        return lastResult
    }

    public func waitPrefix(prefixName: String = "default", engine: WineEngine = .msync) throws -> ProcessResult {
        let manifest = try loadManifest().resolved(for: engine)
        guard !manifest.wineserverBinaryPath.isEmpty,
              FileManager.default.isExecutableFile(atPath: manifest.wineserverBinaryPath) else {
            throw AlloyPlayError.wineBinaryNotFound(manifest.wineserverBinaryPath)
        }

        let prefixURL = paths.prefixDirectory(named: prefixName)
        let environment = envBuilder.buildEnvironment(
            manifest: manifest,
            prefixURL: prefixURL,
            options: LaunchOptions(wineEngine: engine)
        )

        return try execute(
            executablePath: manifest.wineserverBinaryPath,
            arguments: ["-w"],
            environment: environment,
            workingDirectory: nil,
            captureOutput: true
        )
    }

    private func findMoltenVKICD(manifest: RuntimeManifest) -> String? {
        guard let root = manifest.moltenVKRootPath else { return nil }
        let enumerator = FileManager.default.enumerator(atPath: root)
        while let relative = enumerator?.nextObject() as? String {
            if relative.hasSuffix("MoltenVK_icd.json") {
                return URL(fileURLWithPath: root).appendingPathComponent(relative).path
            }
        }
        return nil
    }

    private func execute(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        workingDirectory: URL?,
        captureOutput: Bool
    ) throws -> ProcessResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.environment = environment
        if let workingDirectory {
            process.currentDirectoryURL = workingDirectory
        }

        // Use temporary files instead of Pipes when capturing output so long-lived
        // Wine daemons (wineserver, winedevice.exe) inheriting stdout/stderr FDs
        // cannot block readDataToEndOfFile() after the main Wine process exits.
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        let runID = UUID().uuidString
        let stdoutURL = tempDir.appendingPathComponent("alloyplay-\(runID).stdout")
        let stderrURL = tempDir.appendingPathComponent("alloyplay-\(runID).stderr")
        var stdoutHandle: FileHandle?
        var stderrHandle: FileHandle?

        defer {
            try? stdoutHandle?.close()
            try? stderrHandle?.close()
            if captureOutput {
                try? fm.removeItem(at: stdoutURL)
                try? fm.removeItem(at: stderrURL)
            }
        }

        if captureOutput {
            fm.createFile(atPath: stdoutURL.path, contents: nil)
            fm.createFile(atPath: stderrURL.path, contents: nil)
            stdoutHandle = try FileHandle(forWritingTo: stdoutURL)
            stderrHandle = try FileHandle(forWritingTo: stderrURL)
            process.standardOutput = stdoutHandle
            process.standardError = stderrHandle
        }

        try process.run()
        process.waitUntilExit()

        let stdoutText: String
        let stderrText: String
        if captureOutput {
            try? stdoutHandle?.synchronize()
            try? stderrHandle?.synchronize()
            stdoutText = (try? String(contentsOf: stdoutURL, encoding: .utf8)) ?? ""
            stderrText = (try? String(contentsOf: stderrURL, encoding: .utf8)) ?? ""
        } else {
            stdoutText = ""
            stderrText = ""
        }

        return ProcessResult(
            exitCode: process.terminationStatus,
            stdout: stdoutText,
            stderr: stderrText
        )
    }
}
