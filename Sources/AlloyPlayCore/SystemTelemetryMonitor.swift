import Foundation
import Darwin

public enum ThermalSeverity: String, Sendable, Equatable {
    case nominal = "Nominal"
    case fair = "Warm"
    case serious = "Hot"
    case critical = "Critical"

    public init(from state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .nominal
        }
    }
}

public struct ActiveWineProcess: Sendable, Equatable, Identifiable {
    public let pid: Int32
    public let name: String
    public let cpuPercent: Double
    public let memoryMB: Double

    public var id: Int32 { pid }

    public init(pid: Int32, name: String, cpuPercent: Double, memoryMB: Double) {
        self.pid = pid
        self.name = name
        self.cpuPercent = cpuPercent
        self.memoryMB = memoryMB
    }
}

public struct SystemTelemetrySnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let cpuUsagePercent: Double
    public let memoryUsedGB: Double
    public let memoryTotalGB: Double
    public let socTemperatureCelsius: Double?
    public let peakTemperatureCelsius: Double?
    public let thermalState: ThermalSeverity
    public let activeWineGames: [ActiveWineProcess]
    public let isSteamRunning: Bool

    public init(
        timestamp: Date = Date(),
        cpuUsagePercent: Double = 0,
        memoryUsedGB: Double = 0,
        memoryTotalGB: Double = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0,
        socTemperatureCelsius: Double? = nil,
        peakTemperatureCelsius: Double? = nil,
        thermalState: ThermalSeverity = .nominal,
        activeWineGames: [ActiveWineProcess] = [],
        isSteamRunning: Bool = false
    ) {
        self.timestamp = timestamp
        self.cpuUsagePercent = cpuUsagePercent
        self.memoryUsedGB = memoryUsedGB
        self.memoryTotalGB = memoryTotalGB
        self.socTemperatureCelsius = socTemperatureCelsius
        self.peakTemperatureCelsius = peakTemperatureCelsius
        self.thermalState = thermalState
        self.activeWineGames = activeWineGames
        self.isSteamRunning = isSteamRunning
    }
}

/// Samples real Apple Silicon die temperature (via IOHID thermal sensors, zero sudo),
/// Mach CPU load %, VM memory usage, thermal state, and running Wine game processes.
public final class SystemTelemetrySampler: @unchecked Sendable {
    private let lock = NSLock()
    private var prevUser: UInt64 = 0
    private var prevSystem: UInt64 = 0
    private var prevIdle: UInt64 = 0
    private var prevNice: UInt64 = 0
    private var hasPrevCPU = false

    private let ioKitHandle: UnsafeMutableRawPointer?
    private var cachedHIDClient: UnsafeMutableRawPointer?

    public init() {
        self.ioKitHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
    }

    deinit {
        if let client = cachedHIDClient {
            Unmanaged<AnyObject>.fromOpaque(client).release()
            cachedHIDClient = nil
        }
        if let ioKitHandle {
            dlclose(ioKitHandle)
        }
    }

    /// Zero-fork native Darwin check for running `steam.exe` under Wine (avoids spawning `/bin/ps`
    /// while gaming when the Debug Telemetry HUD is off).
    public func isSteamRunningFast() -> Bool {
        let initialCount = proc_listallpids(nil, 0)
        guard initialCount > 0 else { return false }
        var pids = [pid_t](repeating: 0, count: Int(initialCount) + 64)
        let byteSize = Int32(pids.count * MemoryLayout<pid_t>.stride)
        let count = pids.withUnsafeMutableBufferPointer { buf in
            proc_listallpids(buf.baseAddress, byteSize)
        }
        guard count > 0 else { return false }

        var pathBuf = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        for i in 0..<Int(count) {
            let pid = pids[i]
            guard pid > 0 else { continue }
            let pathLen = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            guard pathLen > 0 else { continue }
            let exePath = String(decoding: pathBuf[..<Int(pathLen)], as: UTF8.self).lowercased()
            guard exePath.contains("wine") else { continue }

            var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
            var argMax: Int = 8192
            var argsBuf = [UInt8](repeating: 0, count: argMax)
            if sysctl(&mib, 3, &argsBuf, &argMax, nil, 0) == 0, argMax > 4 {
                let raw = String(decoding: argsBuf[4..<argMax], as: UTF8.self).lowercased()
                if raw.contains("steam.exe") {
                    return true
                }
            }
        }
        return false
    }

    public func sample() -> SystemTelemetrySnapshot {
        let cpu = sampleCPUUsagePercent()
        let (memUsed, memTotal) = sampleMemoryGB()
        let (avgTemp, peakTemp) = sampleAppleSiliconTemperatures()
        let thermal = ThermalSeverity(from: ProcessInfo.processInfo.thermalState)
        let (games, steamRunning) = sampleWineProcesses()

        return SystemTelemetrySnapshot(
            timestamp: Date(),
            cpuUsagePercent: cpu,
            memoryUsedGB: memUsed,
            memoryTotalGB: memTotal,
            socTemperatureCelsius: avgTemp,
            peakTemperatureCelsius: peakTemp,
            thermalState: thermal,
            activeWineGames: games,
            isSteamRunning: steamRunning
        )
    }

    private func sampleCPUUsagePercent() -> Double {
        var cpuCount: natural_t = 0
        var cpuInfoPtr: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &cpuCount,
            &cpuInfoPtr,
            &numCPUInfo
        )
        guard kr == KERN_SUCCESS, let cpuInfo = cpuInfoPtr else {
            return 0
        }
        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), size)
        }

        var user: UInt64 = 0
        var system: UInt64 = 0
        var idle: UInt64 = 0
        var nice: UInt64 = 0

        let stride = Int(CPU_STATE_MAX)
        for core in 0..<Int(cpuCount) {
            let base = core * stride
            user += UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_USER)]))
            system += UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_SYSTEM)]))
            idle += UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_IDLE)]))
            nice += UInt64(UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_NICE)]))
        }

        lock.lock()
        defer { lock.unlock() }

        defer {
            prevUser = user
            prevSystem = system
            prevIdle = idle
            prevNice = nice
            hasPrevCPU = true
        }

        guard hasPrevCPU else { return 0 }
        let dUser = user >= prevUser ? user - prevUser : 0
        let dSystem = system >= prevSystem ? system - prevSystem : 0
        let dIdle = idle >= prevIdle ? idle - prevIdle : 0
        let dNice = nice >= prevNice ? nice - prevNice : 0
        let total = dUser + dSystem + dIdle + dNice
        guard total > 0 else { return 0 }

        return min(100.0, max(0.0, (Double(dUser + dSystem + dNice) / Double(total)) * 100.0))
    }

    private func sampleMemoryGB() -> (used: Double, total: Double) {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let totalGB = totalBytes / 1_073_741_824.0

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else {
            return (0, totalGB)
        }

        var pageSize: vm_size_t = 16384
        host_page_size(mach_host_self(), &pageSize)
        let active = Double(vmStats.active_count)
        let wired = Double(vmStats.wire_count)
        let compressed = Double(vmStats.compressor_page_count)
        let usedBytes = (active + wired + compressed) * Double(pageSize)
        return (usedBytes / 1_073_741_824.0, totalGB)
    }

    private func sampleAppleSiliconTemperatures() -> (avg: Double?, peak: Double?) {
        typealias CreateFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
        typealias MatchFn = @convention(c) (UnsafeMutableRawPointer, CFDictionary) -> Void
        typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
        typealias CopyPropFn = @convention(c) (UnsafeMutableRawPointer, CFString) -> UnsafeMutableRawPointer?
        typealias CopyEventFn = @convention(c) (UnsafeMutableRawPointer, Int64, Int32, Int32) -> UnsafeMutableRawPointer?
        typealias GetFloatFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Double

        guard let handle = ioKitHandle,
              let sCreate = dlsym(handle, "IOHIDEventSystemClientCreate"),
              let sMatch = dlsym(handle, "IOHIDEventSystemClientSetMatching"),
              let sCopy = dlsym(handle, "IOHIDEventSystemClientCopyServices"),
              let sProp = dlsym(handle, "IOHIDServiceClientCopyProperty"),
              let sEvt = dlsym(handle, "IOHIDServiceClientCopyEvent"),
              let sVal = dlsym(handle, "IOHIDEventGetFloatValue") else {
            return (nil, nil)
        }

        let create = unsafeBitCast(sCreate, to: CreateFn.self)
        let setMatch = unsafeBitCast(sMatch, to: MatchFn.self)
        let copyServices = unsafeBitCast(sCopy, to: CopyServicesFn.self)
        let copyProp = unsafeBitCast(sProp, to: CopyPropFn.self)
        let copyEvt = unsafeBitCast(sEvt, to: CopyEventFn.self)
        let getFloat = unsafeBitCast(sVal, to: GetFloatFn.self)

        lock.lock()
        if cachedHIDClient == nil {
            if let client = create(kCFAllocatorDefault) {
                setMatch(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
                cachedHIDClient = client
            }
        }
        let clientPtr = cachedHIDClient
        lock.unlock()

        guard let client = clientPtr,
              let servicesPtr = copyServices(client) else {
            return (nil, nil)
        }
        let services = Unmanaged<CFArray>.fromOpaque(servicesPtr).takeRetainedValue() as [AnyObject]

        var dieTemps: [Double] = []
        var allTemps: [Double] = []

        for service in services {
            let servicePtr = Unmanaged.passUnretained(service).toOpaque()
            let name: String
            if let propPtr = copyProp(servicePtr, "Product" as CFString) {
                name = (Unmanaged<AnyObject>.fromOpaque(propPtr).takeRetainedValue() as? String) ?? ""
            } else {
                name = ""
            }
            guard let evtPtr = copyEvt(servicePtr, 15, 0, 0) else { continue }
            defer { Unmanaged<AnyObject>.fromOpaque(evtPtr).release() }
            let celsius = getFloat(evtPtr, 15 << 16)
            guard celsius > 10.0, celsius < 130.0 else { continue }
            allTemps.append(celsius)
            let lower = name.lowercased()
            if lower.contains("tdie") || lower.contains("soc") || lower.contains("die") {
                dieTemps.append(celsius)
            }
        }

        let chosen = dieTemps.isEmpty ? allTemps : dieTemps
        guard !chosen.isEmpty else { return (nil, nil) }

        let avg = chosen.reduce(0, +) / Double(chosen.count)
        let peak = chosen.max() ?? avg
        return (avg, peak)
    }

    private func sampleWineProcesses() -> (games: [ActiveWineProcess], steamRunning: Bool) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,pcpu=,rss=,command="]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard let text = String(data: data, encoding: .utf8) else {
                return ([], false)
            }
            return Self.parseWineProcessList(text)
        } catch {
            return ([], false)
        }
    }

    public static func parseWineProcessList(_ psOutput: String) -> (games: [ActiveWineProcess], steamRunning: Bool) {
        let ignoredExeNames: Set<String> = [
            "steam.exe", "steamwebhelper.exe", "steamservice.exe", "steamerrorreporter.exe", "steamerrorreporter64.exe",
            "winedevice.exe", "services.exe", "plugplay.exe", "svchost.exe", "rpcss.exe",
            "explorer.exe", "tabtip.exe", "conhost.exe", "start.exe", "winemenubuilder.exe",
            "winedbg.exe", "crashreportclient.exe", "unitycrashhandler64.exe", "unitycrashhandler32.exe",
            "lsass.exe", "wineboot.exe", "wininit.exe", "csrss.exe", "smss.exe", "spoolsv.exe",
            "msiexec.exe", "reg.exe", "cmd.exe"
        ]

        var games: [ActiveWineProcess] = []
        var steamRunning = false

        for rawLine in psOutput.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count == 4,
                  let pid = Int32(parts[0]),
                  let cpu = Double(parts[1]),
                  let rssKB = Double(parts[2]) else {
                continue
            }

            let command = String(parts[3])
            let lowerCmd = command.lowercased()

            if lowerCmd.contains("steam.exe") {
                steamRunning = true
            }

            // Skip Windows system binaries (C:\windows\system32\...)
            if lowerCmd.contains("c:\\windows\\") || lowerCmd.contains("c:/windows/") {
                continue
            }

            // Detect Windows executables running under Wine (`C:\...\.exe`)
            guard lowerCmd.contains(".exe") else { continue }
            guard let exeToken = extractWindowsExecutableName(from: command) else { continue }
            if ignoredExeNames.contains(exeToken.lowercased()) {
                continue
            }

            if lowerCmd.contains("steamapps") || lowerCmd.contains("c:\\") {
                games.append(ActiveWineProcess(
                    pid: pid,
                    name: exeToken,
                    cpuPercent: cpu,
                    memoryMB: rssKB / 1024.0
                ))
            }
        }

        games.sort { lhs, rhs in
            if abs(lhs.cpuPercent - rhs.cpuPercent) > 2.0 {
                return lhs.cpuPercent > rhs.cpuPercent
            }
            return lhs.memoryMB > rhs.memoryMB
        }
        return (games, steamRunning)
    }

    private static func extractWindowsExecutableName(from command: String) -> String? {
        guard let exeRange = command.range(of: ".exe", options: .caseInsensitive) else {
            return nil
        }
        let prefix = String(command[..<exeRange.upperBound])
        let lastComponent = prefix
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .last
            .map(String.init)
        return lastComponent
    }
}
