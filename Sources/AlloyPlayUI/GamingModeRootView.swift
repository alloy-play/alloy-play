import AppKit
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
    @Published public var steamStatus: SteamStatus?
    @Published public var steamInstallProgress: SteamInstallProgress?
    @Published public var settings: AlloyPlaySettings
    @Published public var statusBanner: String?
    @Published public var isSteamRunning: Bool = false
    @Published public var showingGlobalSettings: Bool = false
    @Published public var telemetry: SystemTelemetrySnapshot = SystemTelemetrySnapshot()
    @Published public var hasLocalD3DMetal: Bool = false
    @Published public var autoCompatSyncedCount: Int = 0

    public let gamepadNavigator: GamepadNavigator
    public let debugHUDState: DebugHUDState

    private let bootstrapper: RuntimeBootstrapper
    private let steamManager: SteamManager
    private let runner: WineProcessRunner
    private let profileStore: GameProfileStore
    private let telemetrySampler: SystemTelemetrySampler
    private let hudController: DebugTelemetryHUDController
    private var telemetryTask: Task<Void, Never>?

    public init(
        bootstrapper: RuntimeBootstrapper = RuntimeBootstrapper(),
        steamManager: SteamManager = SteamManager(),
        runner: WineProcessRunner = WineProcessRunner(),
        profileStore: GameProfileStore = GameProfileStore()
    ) {
        self.bootstrapper = bootstrapper
        self.steamManager = steamManager
        self.runner = runner
        self.profileStore = profileStore
        self.telemetrySampler = SystemTelemetrySampler()
        self.settings = profileStore.loadSettings()
        self.hasLocalD3DMetal = AlloyPlayPaths.detectLocalD3DMetalLibrary() != nil
        self.gamepadNavigator = GamepadNavigator()
        self.debugHUDState = DebugHUDState()
        self.hudController = DebugTelemetryHUDController(state: debugHUDState)

        configureCallbacks()
        syncHUDVisibility()
    }

    deinit {
        telemetryTask?.cancel()
    }

    public func updateSettings(_ mutate: (inout AlloyPlaySettings) -> Void) {
        mutate(&settings)
        try? profileStore.saveSettings(settings)
        syncHUDVisibility()
    }

    public func setDebugMode(_ enabled: Bool) {
        updateSettings { $0.debugMode = enabled }
    }

    public func cycleHUDCorner() {
        let all = HUDCorner.allCases
        let next: HUDCorner
        if let idx = all.firstIndex(of: settings.hudCorner) {
            next = all[(idx + 1) % all.count]
        } else {
            next = .topRight
        }
        updateSettings { $0.hudCorner = next }
    }

    public func refreshStatus() {
        gamepadNavigator.refreshAndBindControllers()
        steamStatus = steamManager.status(inPrefix: "default")
        isSteamRunning = steamManager.isSteamProcessRunning()
        updateHUDPipelineLabels()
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
            refreshStatus()
            startTelemetryLoop()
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
            refreshStatus()
            statusBanner = "Steam installed cleanly. Ready to start Gaming Mode."
        } catch {
            steamInstallProgress = nil
            statusBanner = "Steam install failed: \(error.localizedDescription)"
        }
    }

    public func startSteam() async {
        statusBanner = nil
        if !(steamStatus?.isInstalled ?? steamManager.isSteamInstalled(inPrefix: "default")) {
            await installSteam()
            guard steamStatus?.isInstalled == true else { return }
        }

        // Apply global Auto-Compat sync before launching Steam
        if settings.autoSyncSteamLaunchOptions && !steamManager.isSteamProcessRunning() {
            autoCompatSyncedCount = steamManager.syncAutoCompatToSteam(inPrefix: "default")
        }

        do {
            let options = SteamLaunchOptions(
                gamepadUI: true,
                disableCEFSandbox: true,
                disableCEFGPU: false,
                backend: settings.defaultBackend,
                enableMetalHUD: settings.effectiveMetalHUD
            )
            let process = try steamManager.launchSteam(inPrefix: "default", options: options)
            isSteamRunning = true
            updateHUDPipelineLabels()

            let hudText = settings.effectiveMetalHUD ? " + Metal FPS HUD" : ""
            statusBanner = "Starting Steam Gaming Mode (-gamepadui) on \(settings.defaultBackend.rawValue.uppercased())\(hudText)..."

            Task.detached { [weak self] in
                for _ in 0..<15 {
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
                    self?.refreshStatus()
                }
            }
        } catch {
            statusBanner = "Failed to start Steam: \(error.localizedDescription)"
        }
    }

    public func runCommonRedistInstall() {
        statusBanner = "Checking & installing DirectX / VC++ redistributables in background..."
        Task.detached { [steamManager] in
            let installed = steamManager.installCommonRedistIfNeeded(inPrefix: "default", force: false)
            await MainActor.run { [weak self] in
                if installed.isEmpty {
                    self?.statusBanner = "DirectX & VC++ redistributables are already up to date."
                } else {
                    self?.statusBanner = "Installed redistributables: \(installed.joined(separator: ", "))."
                }
            }
        }
    }

    public func forceKillActiveGames() {
        let killed = steamManager.forceKillActiveGames()
        if killed.isEmpty {
            statusBanner = "No active Windows game process found."
        } else {
            statusBanner = "Force-stopped game process: \(killed.joined(separator: ", "))."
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

    private func configureCallbacks() {
        debugHUDState.onCycleCorner = { [weak self] in
            self?.cycleHUDCorner()
        }
        debugHUDState.onClose = { [weak self] in
            self?.setDebugMode(false)
        }
        debugHUDState.onForceKillGame = { [weak self] in
            self?.forceKillActiveGames()
        }

        gamepadNavigator.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case .confirm, .launchSteamBigPicture:
                if !self.showingGlobalSettings {
                    Task { await self.startSteam() }
                }
            case .back:
                if self.showingGlobalSettings {
                    self.showingGlobalSettings = false
                }
            case .gameSettings:
                self.showingGlobalSettings.toggle()
            case .toggleDebugHUD:
                self.setDebugMode(!self.settings.debugMode)
            case .moveLeft, .moveRight, .moveUp, .moveDown:
                break
            }
        }
    }

    private func syncHUDVisibility() {
        updateHUDPipelineLabels()
        hudController.setVisible(settings.debugMode, corner: settings.hudCorner)
    }

    private func updateHUDPipelineLabels() {
        debugHUDState.activeBackendLabel = settings.defaultBackend.rawValue.uppercased()
        debugHUDState.activeFlagsLabel = settings.autoSyncSteamLaunchOptions ? "Auto-Compat (-dx11 UE5)" : ""
        debugHUDState.metalHUDEnabled = settings.effectiveMetalHUD
    }

    private func startTelemetryLoop() {
        telemetryTask?.cancel()
        telemetryTask = Task.detached { [weak self, telemetrySampler] in
            while !Task.isCancelled {
                let snap = telemetrySampler.sample()
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.telemetry = snap
                    self.isSteamRunning = snap.isSteamRunning
                    self.debugHUDState.snapshot = snap
                }
                try? await Task.sleep(for: .milliseconds(1500))
            }
        }
    }
}

public struct GamingModeRootView: View {
    @StateObject private var model: AlloyPlayAppModel
    @FocusState private var isRootFocused: Bool

    public init(model: AlloyPlayAppModel = AlloyPlayAppModel()) {
        _model = StateObject(wrappedValue: model)
    }

    public var body: some View {
        Group {
            switch model.bootState {
            case .bootstrapping(let progress):
                firstRunProgressView(progress)
            case .ready(let result):
                launcherShellView(result)
            case .failed(let message):
                errorView(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(
                colors: [Color(red: 0.06, green: 0.09, blue: 0.14), Color(red: 0.02, green: 0.03, blue: 0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        )
        .foregroundStyle(.white)
        .focusable()
        .focused($isRootFocused)
        .onKeyPress(.return) {
            if !model.showingGlobalSettings {
                Task { await model.startSteam() }
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.escape) {
            if model.showingGlobalSettings {
                model.showingGlobalSettings = false
                return .handled
            }
            return .ignored
        }
        .sheet(isPresented: $model.showingGlobalSettings) {
            GlobalGameSettingsSheet(
                settings: model.settings,
                hasLocalD3DMetal: model.hasLocalD3DMetal,
                isSteamRunning: model.isSteamRunning,
                onSave: { updated in
                    model.updateSettings { $0 = updated }
                    model.showingGlobalSettings = false
                },
                onInstallRedist: {
                    model.runCommonRedistInstall()
                },
                onStopWine: {
                    model.forceStopWine()
                },
                onDismiss: {
                    model.showingGlobalSettings = false
                }
            )
        }
        .task {
            isRootFocused = true
            await model.ensureRuntimeReady()
        }
    }

    private func firstRunProgressView(_ progress: BootstrapProgress) -> some View {
        VStack(spacing: 20) {
            Text("ALLOYPLAY")
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .tracking(4)

            Text("Preparing Gaming Mode Runtime from CDN")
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

    private func launcherShellView(_ result: BootstrapResult) -> some View {
        let steamInstalled = model.steamStatus?.isInstalled ?? false

        return VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "gamecontroller.fill")
                        .font(.title3)
                        .foregroundStyle(.cyan)
                    Text("ALLOYPLAY")
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .tracking(2.5)
                }

                Text("Wine \(result.manifest.wineVersion)")
                    .font(.caption.monospaced())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.white.opacity(0.08), in: Capsule())
                    .foregroundStyle(.white.opacity(0.75))

                HStack(spacing: 6) {
                    Circle()
                        .fill(model.gamepadNavigator.connectedControllerNames.isEmpty ? Color.gray : Color.green)
                        .frame(width: 7, height: 7)
                    Text(model.gamepadNavigator.connectedControllerNames.first ?? "No Gamepad")
                        .font(.caption)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.07), in: Capsule())

                Spacer()

                Button {
                    model.setDebugMode(!model.settings.debugMode)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                        Text(debugToggleLabel)
                            .font(.caption.monospaced())
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        (model.settings.debugMode ? Color.green : Color.white)
                            .opacity(model.settings.debugMode ? 0.22 : 0.08),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            model.settings.debugMode ? Color.green.opacity(0.6) : Color.white.opacity(0.15),
                            lineWidth: 1
                        )
                    )
                    .foregroundStyle(model.settings.debugMode ? .green : .white.opacity(0.85))
                }
                .buttonStyle(.plain)

                Button {
                    model.showingGlobalSettings = true
                } label: {
                    Label("Game Settings", systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)

            Spacer()

            // Single focused storefront launcher card: Start Steam
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(Color.cyan.opacity(0.16))
                            .frame(width: 72, height: 72)
                        Image(systemName: "play.tv.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(.cyan)
                    }

                    Text("Steam Gaming Mode")
                        .font(.system(size: 28, weight: .bold, design: .rounded))

                    Text(steamInstalled ? "Windows Steam Client · Big Picture (-gamepadui)" : "Will auto-download Steam from Valve CDN on first launch")
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                }

                // Active global settings pills
                HStack(spacing: 8) {
                    statusPill(model.settings.defaultBackend.rawValue.uppercased(), color: .cyan)
                    statusPill(model.settings.autoSyncSteamLaunchOptions ? "Auto-Compat ON" : "Auto-Compat OFF", color: model.settings.autoSyncSteamLaunchOptions ? .green : .gray)
                    if model.settings.effectiveMetalHUD {
                        statusPill("Metal FPS HUD ON", color: .green)
                    }
                    if model.isSteamRunning {
                        statusPill("Running", color: .green)
                    }
                }

                if let installProgress = model.steamInstallProgress {
                    VStack(spacing: 6) {
                        ProgressView(value: installProgress.fractionCompleted, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(.cyan)
                        Text(installProgress.message)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    .frame(maxWidth: 380)
                }

                // Single primary launcher button: Start Steam
                Button {
                    Task { await model.startSteam() }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "play.fill")
                        Text("Start Steam")
                            .font(.headline.weight(.bold))
                    }
                    .frame(minWidth: 240)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
                .controlSize(.large)
                .disabled(model.steamInstallProgress != nil)
            }
            .padding(.horizontal, 44)
            .padding(.vertical, 36)
            .frame(maxWidth: 520)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            )

            if let banner = model.statusBanner {
                Text(banner)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: 520)
                    .padding(.top, 16)
            }

            Spacer()

            // Bottom controller legend
            HStack(spacing: 22) {
                gamepadPrompt("A", "Start Steam")
                gamepadPrompt("X", "Game Settings")
                gamepadPrompt("RB", "Toggle Debug HUD")
                Spacer()
                Text("HUD: \(model.settings.hudCorner.rawValue)")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 10)
            .background(.black.opacity(0.45))
        }
    }

    private var debugToggleLabel: String {
        if model.settings.debugMode {
            if let temp = model.telemetry.socTemperatureCelsius {
                return String(format: "Debug HUD · %.0f°C", temp)
            }
            return "Debug HUD ON"
        }
        return "Debug HUD OFF"
    }

    private func statusPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.monospaced().weight(.semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }

    private func gamepadPrompt(_ glyph: String, _ label: String) -> some View {
        HStack(spacing: 6) {
            Text(glyph)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .frame(minWidth: 20, minHeight: 20)
                .padding(.horizontal, 4)
                .background(.white.opacity(0.18), in: Capsule())
            Text(label)
                .font(.caption)
                .foregroundStyle(.white.opacity(0.8))
        }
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

@MainActor
private final class GlobalSettingsDraft: ObservableObject {
    @Published var defaultBackend: GraphicsBackend
    @Published var autoSyncSteamLaunchOptions: Bool
    @Published var debugMode: Bool
    @Published var enableMetalHUD: Bool
    @Published var hudCorner: HUDCorner

    init(settings: AlloyPlaySettings) {
        self.defaultBackend = settings.defaultBackend
        self.autoSyncSteamLaunchOptions = settings.autoSyncSteamLaunchOptions
        self.debugMode = settings.debugMode
        self.enableMetalHUD = settings.enableMetalHUD
        self.hudCorner = settings.hudCorner
    }

    func toSettings() -> AlloyPlaySettings {
        AlloyPlaySettings(
            debugMode: debugMode,
            hudCorner: hudCorner,
            defaultBackend: defaultBackend,
            autoSyncSteamLaunchOptions: autoSyncSteamLaunchOptions,
            enableMetalHUD: enableMetalHUD
        )
    }
}

private struct GlobalGameSettingsSheet: View {
    let hasLocalD3DMetal: Bool
    let isSteamRunning: Bool
    let onSave: (AlloyPlaySettings) -> Void
    let onInstallRedist: () -> Void
    let onStopWine: () -> Void
    let onDismiss: () -> Void

    @StateObject private var draft: GlobalSettingsDraft

    init(
        settings: AlloyPlaySettings,
        hasLocalD3DMetal: Bool,
        isSteamRunning: Bool,
        onSave: @escaping (AlloyPlaySettings) -> Void,
        onInstallRedist: @escaping () -> Void,
        onStopWine: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.hasLocalD3DMetal = hasLocalD3DMetal
        self.isSteamRunning = isSteamRunning
        self.onSave = onSave
        self.onInstallRedist = onInstallRedist
        self.onStopWine = onStopWine
        self.onDismiss = onDismiss
        _draft = StateObject(wrappedValue: GlobalSettingsDraft(settings: settings))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Game Settings")
                        .font(.title3.bold())
                    Text("Applies globally to Steam & all Windows games")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { onDismiss() }
                    .buttonStyle(.bordered)
            }

            Divider()

            // Graphics Backend (short labels so segmented control never overflows)
            VStack(alignment: .leading, spacing: 8) {
                Text("Graphics Backend")
                    .font(.subheadline.weight(.semibold))

                Picker("Graphics Backend", selection: $draft.defaultBackend) {
                    Text("DXMT").tag(GraphicsBackend.dxmt)
                    Text("DXVK").tag(GraphicsBackend.dxvk)
                    Text("D3DMetal").tag(GraphicsBackend.d3dmetal)
                    Text("WineD3D").tag(GraphicsBackend.wined3d)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)

                Text(backendDescription(draft.defaultBackend))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Global switches card
            VStack(alignment: .leading, spacing: 12) {
                settingToggleRow(
                    title: "Auto-Compat Detection",
                    subtitle: "Auto-apply flags like -dx11 for Unreal Engine 5 games",
                    isOn: $draft.autoSyncSteamLaunchOptions
                )

                Divider()

                settingToggleRow(
                    title: "Debug Telemetry HUD",
                    subtitle: "Floating corner popup (Temp, CPU, RAM) + Metal FPS HUD",
                    isOn: $draft.debugMode
                )

                Divider()

                settingToggleRow(
                    title: "Always Show Apple Metal FPS HUD",
                    subtitle: "Draws real-time FPS & frame time on game window",
                    isOn: $draft.enableMetalHUD
                )
            }
            .padding(14)
            .background(.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))

            // HUD Corner selector
            VStack(alignment: .leading, spacing: 8) {
                Text("Debug HUD Corner")
                    .font(.subheadline.weight(.semibold))

                Picker("HUD Corner", selection: $draft.hudCorner) {
                    ForEach(HUDCorner.allCases, id: \.self) { corner in
                        Text(corner.rawValue).tag(corner)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: .infinity)
            }

            Divider()

            // Footer actions
            HStack(spacing: 10) {
                Button("Install _CommonRedist") {
                    onInstallRedist()
                }
                .buttonStyle(.bordered)

                if isSteamRunning {
                    Button("Stop Wine") {
                        onStopWine()
                    }
                    .buttonStyle(.bordered)
                    .tint(.red)
                }

                Spacer()

                Button("Save Settings") {
                    onSave(draft.toSettings())
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func settingToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    private func backendDescription(_ backend: GraphicsBackend) -> String {
        switch backend {
        case .dxmt:
            return "Recommended — translates DirectX 10/11 directly to Apple Metal (best performance on Apple Silicon)."
        case .dxvk:
            return "DirectX 9/10/11 via Vulkan + MoltenVK. Useful fallback for older titles."
        case .d3dmetal:
            return hasLocalD3DMetal
                ? "Local Apple Game Porting Toolkit detected — supports DirectX 11 & DirectX 12."
                : "Apple D3DMetal (GPTK) not detected on this Mac. Install GPTK locally to enable DX12."
        case .wined3d:
            return "Built-in Wine fallback renderer (lowest performance, compatibility testing only)."
        }
    }
}
