import SwiftUI
import GameController
import AlloyPlayCore

public enum AppBootState: Sendable, Equatable {
    case bootstrapping(BootstrapProgress)
    case ready(BootstrapResult)
    case failed(String)
}

@MainActor
public final class AlloyPlayAppModel: ObservableObject {
    @Published public var bootState: AppBootState = .bootstrapping(
        BootstrapProgress(stage: .resolvingCatalog, message: "Connecting to AlloyPlay CDN...", fractionCompleted: 0.0)
    )
    @Published public var connectedControllers: [String] = []
    @Published public var steamStatus: SteamStatus?
    @Published public var steamInstallProgress: SteamInstallProgress?
    @Published public var selectedBackend: GraphicsBackend = .dxmt
    @Published public var enableMetalHUD: Bool = false
    @Published public var disableCEFGPU: Bool = false
    @Published public var statusBanner: String?
    @Published public var isSteamRunning: Bool = false

    private let bootstrapper: RuntimeBootstrapper
    private let steamManager: SteamManager
    private let runner: WineProcessRunner

    public init(
        bootstrapper: RuntimeBootstrapper = RuntimeBootstrapper(),
        steamManager: SteamManager = SteamManager(),
        runner: WineProcessRunner = WineProcessRunner()
    ) {
        self.bootstrapper = bootstrapper
        self.steamManager = steamManager
        self.runner = runner
        refreshControllers()
    }

    public func refreshControllers() {
        connectedControllers = GCController.controllers().map { $0.vendorName ?? "Controller" }
    }

    public func refreshSteamStatus() {
        steamStatus = steamManager.status(inPrefix: "default")
    }

    /// Automatically invoked on app launch so end users never run manual setup scripts.
    public func ensureRuntimeReady(force: Bool = false) async {
        bootState = .bootstrapping(
            BootstrapProgress(stage: .resolvingCatalog, message: "Checking AlloyPlay CDN catalog...", fractionCompleted: 0.01)
        )

        do {
            let result = try await bootstrapper.ensureReady(
                options: BootstrapOptions(forceRedownload: force, initializeDefaultPrefix: true),
                onProgress: { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.bootState = .bootstrapping(progress)
                    }
                }
            )
            bootState = .ready(result)
            refreshSteamStatus()
        } catch {
            bootState = .failed(error.localizedDescription)
        }
    }

    public func installSteam() async {
        statusBanner = nil
        steamInstallProgress = SteamInstallProgress(
            stage: .resolvingCatalog,
            message: "Preparing Steam installation from Valve CDN...",
            fractionCompleted: 0.02
        )

        do {
            let status = try await steamManager.installSteam(inPrefix: "default") { [weak self] progress in
                Task { @MainActor [weak self] in
                    self?.steamInstallProgress = progress
                }
            }
            steamStatus = status
            steamInstallProgress = nil
            statusBanner = "Steam installed cleanly. Ready to launch Gaming Mode (-gamepadui)."
        } catch {
            steamInstallProgress = nil
            statusBanner = "Steam install failed: \(error.localizedDescription)"
        }
    }

    public func launchSteamGamingMode() async {
        statusBanner = nil
        if !(steamStatus?.isInstalled ?? steamManager.isSteamInstalled(inPrefix: "default")) {
            await installSteam()
            guard steamStatus?.isInstalled == true else { return }
        }

        do {
            let options = SteamLaunchOptions(
                gamepadUI: true,
                disableCEFSandbox: true,
                disableCEFGPU: disableCEFGPU,
                backend: selectedBackend,
                enableMetalHUD: enableMetalHUD
            )
            let process = try steamManager.launchSteam(inPrefix: "default", options: options)
            isSteamRunning = true
            statusBanner = "Launching Steam Gaming Mode (-gamepadui) — games use \(selectedBackend.rawValue.uppercased())..."

            Task.detached { [weak self] in
                // Poll Steam's bootstrap log for a few seconds so first-run updates show live progress
                for _ in 0..<20 {
                    try? await Task.sleep(for: .seconds(1))
                    let line = self?.steamManager.latestBootstrapLogLine(inPrefix: "default")
                    await MainActor.run {
                        if let line, self?.isSteamRunning == true {
                            self?.statusBanner = line
                        }
                    }
                    if !process.isRunning { break }
                }
                process.waitUntilExit()
                await MainActor.run {
                    self?.isSteamRunning = false
                    self?.refreshSteamStatus()
                }
            }
        } catch {
            statusBanner = "Failed to launch Steam: \(error.localizedDescription)"
        }
    }

    public func forceStopWine() {
        do {
            _ = try runner.killPrefix(prefixName: "default")
            isSteamRunning = false
            statusBanner = "Stopped all Wine processes in prefix 'default'."
        } catch {
            statusBanner = "Failed to stop Wine: \(error.localizedDescription)"
        }
    }
}

public struct GamingModeRootView: View {
    @StateObject private var model: AlloyPlayAppModel

    public init(model: AlloyPlayAppModel = AlloyPlayAppModel()) {
        _model = StateObject(wrappedValue: model)
    }

    public var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.07, green: 0.09, blue: 0.13), Color(red: 0.03, green: 0.04, blue: 0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            switch model.bootState {
            case .bootstrapping(let progress):
                firstRunProgressView(progress)
            case .ready(let result):
                readyShellView(result)
            case .failed(let message):
                errorView(message)
            }
        }
        .foregroundStyle(.white)
        .task {
            await model.ensureRuntimeReady()
        }
    }

    private func firstRunProgressView(_ progress: BootstrapProgress) -> some View {
        VStack(spacing: 20) {
            Text("ALLOYPLAY")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .tracking(4)

            Text("Preparing Gaming Mode Runtime")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.8))

            ProgressView(value: progress.fractionCompleted, total: 1.0)
                .progressViewStyle(.linear)
                .tint(.cyan)
                .frame(maxWidth: 420)

            Text(progress.message)
                .font(.callout)
                .foregroundStyle(.white.opacity(0.75))

            if let downloaded = progress.bytesDownloaded {
                Text(formatBytes(downloaded, total: progress.totalBytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .padding(40)
    }

    private func readyShellView(_ result: BootstrapResult) -> some View {
        let steamInstalled = model.steamStatus?.isInstalled ?? false
        let gameCount = model.steamStatus?.installedGames.count ?? 0

        return VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text("ALLOYPLAY GAMING MODE")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .tracking(3)

                Text("Wine \(result.manifest.wineVersion)  •  DXMT \(result.manifest.dxmtVersion)  •  Controllers: \(model.connectedControllers.count)")
                    .font(.callout.monospaced())
                    .foregroundStyle(.cyan)
            }

            VStack(spacing: 14) {
                HStack {
                    Text("Steam Client (Windows)")
                        .font(.headline)
                    Spacer()
                    Text(steamInstalled ? "Installed (\(gameCount) games)" : "Not installed")
                        .font(.subheadline.monospaced())
                        .foregroundStyle(steamInstalled ? .green : .orange)
                }

                if let installProgress = model.steamInstallProgress {
                    VStack(spacing: 8) {
                        ProgressView(value: installProgress.fractionCompleted, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(.cyan)
                        Text(installProgress.message)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }

                HStack(spacing: 16) {
                    Picker("Graphics Backend", selection: $model.selectedBackend) {
                        ForEach(GraphicsBackend.allCases, id: \.self) { backend in
                            Text(backend.rawValue.uppercased()).tag(backend)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 360)

                    Toggle("Metal HUD", isOn: $model.enableMetalHUD)
                        .toggleStyle(.switch)

                    Toggle("Safe CEF", isOn: $model.disableCEFGPU)
                        .toggleStyle(.switch)
                }
                .font(.caption)

                HStack(spacing: 14) {
                    Button(steamInstalled ? "Launch Steam Gaming Mode (-gamepadui)" : "Install & Launch Steam (Valve CDN)") {
                        Task { await model.launchSteamGamingMode() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.cyan)
                    .disabled(model.steamInstallProgress != nil)

                    if model.isSteamRunning {
                        Button("Stop Wine") {
                            model.forceStopWine()
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                    } else {
                        Button("Check CDN Updates") {
                            Task { await model.ensureRuntimeReady(force: false) }
                        }
                        .buttonStyle(.bordered)
                    }

                    Button("Refresh") {
                        model.refreshControllers()
                        model.refreshSteamStatus()
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(24)
            .frame(maxWidth: 680)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))

            if let banner = model.statusBanner {
                Text(banner)
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 640)
            }
        }
        .padding(40)
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Text("Runtime Setup Interrupted")
                .font(.title2.bold())
            Text(message)
                .font(.callout)
                .foregroundStyle(.red.opacity(0.9))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            Button("Retry CDN Fetch") {
                Task { await model.ensureRuntimeReady(force: false) }
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
        }
        .padding(40)
    }

    private func formatBytes(_ downloaded: Int64, total: Int64?) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        let dl = formatter.string(fromByteCount: downloaded)
        if let total, total > 0 {
            return "\(dl) / \(formatter.string(fromByteCount: total))"
        }
        return dl
    }
}
