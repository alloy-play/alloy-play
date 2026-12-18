import Foundation

public struct DoctorCheck: Sendable, Equatable {
    public let name: String
    public let passed: Bool
    public let detail: String

    public init(name: String, passed: Bool, detail: String) {
        self.name = name
        self.passed = passed
        self.detail = detail
    }
}

public struct DoctorReport: Sendable, Equatable {
    public let checks: [DoctorCheck]

    public var isHealthy: Bool {
        checks.allSatisfy { $0.passed }
    }
}

public struct EnvironmentDoctor: Sendable {
    private let paths: AlloyPlayPaths

    public init(paths: AlloyPlayPaths = AlloyPlayPaths()) {
        self.paths = paths
    }

    public func run() -> DoctorReport {
        var checks: [DoctorCheck] = []
        let fm = FileManager.default

        // 1. Architecture
        #if arch(arm64)
        checks.append(DoctorCheck(name: "Apple Silicon", passed: true, detail: "arm64 host detected"))
        #else
        checks.append(DoctorCheck(name: "Apple Silicon", passed: false, detail: "Non-arm64 host"))
        #endif

        // 2. macOS version
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let versionString = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        checks.append(DoctorCheck(
            name: "macOS 14+",
            passed: version.majorVersion >= 14,
            detail: "macOS \(versionString)"
        ))

        // 3. Rosetta 2
        let rosettaInstalled = fm.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
            || fm.fileExists(atPath: "/usr/libexec/rosetta/oahd")
        checks.append(DoctorCheck(
            name: "Rosetta 2",
            passed: rosettaInstalled,
            detail: rosettaInstalled ? "Installed" : "Missing — install with `softwareupdate --install-rosetta`"
        ))

        // 4. Runtime manifest & Wine binary
        if let manifest = try? RuntimeManifest.load(from: paths.manifestURL) {
            let wineExists = fm.isExecutableFile(atPath: manifest.wineBinaryPath)
            checks.append(DoctorCheck(
                name: "Wine Runtime",
                passed: wineExists,
                detail: wineExists
                    ? "\(manifest.wineVersion) (\(manifest.wineBinaryPath))"
                    : "Manifest exists, but wine binary missing at \(manifest.wineBinaryPath)"
            ))

            if let msyncVer = manifest.wineMSyncVersion, let msyncBin = manifest.wineMSyncBinaryPath {
                let msyncOk = fm.isExecutableFile(atPath: msyncBin)
                checks.append(DoctorCheck(
                    name: "Wine MSync Engine",
                    passed: msyncOk,
                    detail: msyncOk ? "\(msyncVer) (\(msyncBin))" : "Missing at \(msyncBin)"
                ))
            }

            let dxmtExists = fm.fileExists(atPath: manifest.dxmtRootPath)
            checks.append(DoctorCheck(
                name: "DXMT Backend",
                passed: dxmtExists,
                detail: dxmtExists ? "\(manifest.dxmtVersion)" : "Missing at \(manifest.dxmtRootPath)"
            ))
        } else {
            checks.append(DoctorCheck(
                name: "Wine Runtime",
                passed: false,
                detail: "Not yet fetched — launches automatically in AlloyPlayApp or via `alloyplay bootstrap`"
            ))
        }

        // 5. Optional local Apple D3DMetal (informational; not required)
        if let d3dMetal = AlloyPlayPaths.detectLocalD3DMetalLibrary() {
            checks.append(DoctorCheck(
                name: "Local D3DMetal (Optional)",
                passed: true,
                detail: "Detected at \(d3dMetal.path)"
            ))
        }

        // 6. Default prefix
        let defaultPrefix = paths.prefixDirectory(named: "default")
        let prefixReady = fm.fileExists(atPath: defaultPrefix.appendingPathComponent("drive_c").path)
        checks.append(DoctorCheck(
            name: "Default Prefix",
            passed: prefixReady,
            detail: prefixReady
                ? defaultPrefix.path
                : "Not initialized — run `alloyplay prefix init`"
        ))

        return DoctorReport(checks: checks)
    }
}
