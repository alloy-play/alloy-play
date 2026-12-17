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
    @Published public var isStoppingSteam: Bool = false
    @Published public var showingGlobalSettings: Bool = false
    @Published public var telemetry: SystemTelemetrySnapshot = SystemTelemetrySnapshot()
    @Published public var hasLocalD3DMetal: Bool = false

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
        syncHUDState()
    }

    deinit {
        telemetryTask?.cancel()
    }

    public func updateSettings(_ mutate: (inout AlloyPlaySettings) -> Void) {
        mutate(&settings)
        try? profileStore.saveSettings(settings)
        syncHUDState()
    }

    public func setDebugMode(_ enabled: Bool) {
        updateSettings { $0.debugMode = enabled }
    }

    public func toggleDarkLightMode() {
        updateSettings { s in
            s.appearance = (s.appearance == .dark) ? .light : .dark
        }
    }

    public func setLanguage(_ language: AppLanguage) {
        updateSettings { $0.language = language }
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
        syncHUDState()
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
            statusBanner = AlloyPlayStrings(settings.language).t(.bannerSteamInstalled)
        } catch {
            steamInstallProgress = nil
            statusBanner = "\(AlloyPlayStrings(settings.language).t(.bannerSteamInstallFailed)): \(error.localizedDescription)"
        }
    }

    public func startSteam() async {
        statusBanner = nil
        if !(steamStatus?.isInstalled ?? steamManager.isSteamInstalled(inPrefix: "default")) {
            await installSteam()
            guard steamStatus?.isInstalled == true else { return }
        }

        if settings.autoSyncSteamLaunchOptions && !steamManager.isSteamProcessRunning() {
            _ = steamManager.syncAutoCompatToSteam(inPrefix: "default")
        }

        do {
            let options = SteamLaunchOptions(
                gamepadUI: true,
                disableCEFSandbox: true,
                disableCEFGPU: false,
                backend: settings.defaultBackend,
                enableMetalHUD: settings.effectiveMetalHUD,
                fpsCap: settings.fpsCap.optionalValue
            )
            let process = try steamManager.launchSteam(inPrefix: "default", options: options)
            isSteamRunning = true
            syncHUDState()

            let capText = settings.fpsCap == .unlimited ? "" : " · \(settings.fpsCap.rawValue) FPS"
            let hudText = settings.effectiveMetalHUD ? " · Metal HUD" : ""
            statusBanner = "Steam Gaming Mode (-gamepadui) · \(settings.defaultBackend.rawValue.uppercased())\(capText)\(hudText)"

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

    public func stopSteam() {
        guard !isStoppingSteam else { return }
        isStoppingSteam = true
        statusBanner = AlloyPlayStrings(settings.language).t(.bannerStoppingSteam)
        Task.detached { [runner] in
            let killResult: Result<Void, Error>
            do {
                _ = try runner.killPrefix(prefixName: "default")
                killResult = .success(())
            } catch {
                killResult = .failure(error)
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isStoppingSteam = false
                let strings = AlloyPlayStrings(self.settings.language)
                switch killResult {
                case .success:
                    self.isSteamRunning = false
                    self.refreshStatus()
                    self.statusBanner = strings.t(.bannerSteamStopped)
                case .failure(let error):
                    self.statusBanner = "\(error.localizedDescription)"
                }
            }
        }
    }

    public func runCommonRedistInstall() {
        statusBanner = AlloyPlayStrings(settings.language).t(.bannerRedistChecking)
        Task.detached { [steamManager] in
            let installed = steamManager.installCommonRedistIfNeeded(inPrefix: "default", force: false)
            await MainActor.run { [weak self] in
                guard let self else { return }
                let strings = AlloyPlayStrings(self.settings.language)
                if installed.isEmpty {
                    self.statusBanner = strings.t(.bannerRedistUpToDate)
                } else {
                    self.statusBanner = "\(strings.t(.bannerRedistInstalled)): \(installed.joined(separator: ", "))."
                }
            }
        }
    }

    public func forceKillActiveGames() {
        let killed = steamManager.forceKillActiveGames()
        let strings = AlloyPlayStrings(settings.language)
        if killed.isEmpty {
            statusBanner = strings.t(.bannerNoActiveGame)
        } else {
            statusBanner = "\(strings.t(.bannerForceStopped)): \(killed.joined(separator: ", "))."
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
                    if self.isSteamRunning {
                        self.stopSteam()
                    } else {
                        Task { await self.startSteam() }
                    }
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

    private func syncHUDState() {
        debugHUDState.activeBackendLabel = settings.defaultBackend.rawValue.uppercased()
        var flagParts: [String] = []
        if settings.autoSyncSteamLaunchOptions { flagParts.append("Auto-Compat") }
        if settings.fpsCap != .unlimited { flagParts.append("Cap \(settings.fpsCap.rawValue) FPS") }
        debugHUDState.activeFlagsLabel = flagParts.joined(separator: " · ")
        debugHUDState.metalHUDEnabled = settings.effectiveMetalHUD
        debugHUDState.appearance = settings.appearance
        debugHUDState.language = settings.language
        applyNSApplicationAppearance(settings.appearance)
        hudController.setVisible(settings.debugMode, corner: settings.hudCorner)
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

    private var s: AlloyPlayStrings { AlloyPlayStrings(model.settings.language) }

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
        .background(LiquidGlassBackdrop())
        .applyAppAppearance(model.settings.appearance)
        .focusable()
        .focused($isRootFocused)
        .onKeyPress(.return) {
            if !model.showingGlobalSettings && !model.isSteamRunning {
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
                    model.stopSteam()
                },
                onDismiss: {
                    model.showingGlobalSettings = false
                }
            )
            .applyAppAppearance(model.settings.appearance)
        }
        .task {
            isRootFocused = true
            await model.ensureRuntimeReady()
        }
    }

    private func firstRunProgressView(_ progress: BootstrapProgress) -> some View {
        VStack(spacing: 20) {
            Text("ALLOYPLAY")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .tracking(4)

            Text(s.t(.preparingRuntime))
                .font(.title3)
                .foregroundStyle(.secondary)

            ProgressView(value: progress.fractionCompleted, total: 1.0)
                .progressViewStyle(.linear)
                .tint(.cyan)
                .frame(maxWidth: 420)

            Text(progress.message)
                .font(.callout)
                .foregroundStyle(.secondary)

            if let downloaded = progress.bytesDownloaded {
                Text(formatBytes(downloaded, total: progress.totalBytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(36)
        .liquidGlassSurface(cornerRadius: 28)
        .padding(40)
    }

    private func launcherShellView(_ result: BootstrapResult) -> some View {
        let steamInstalled = model.steamStatus?.isInstalled ?? false

        return VStack(spacing: 0) {
            topToolbar(result)
                .padding(.horizontal, 24)
                .padding(.top, 18)

            Spacer()

            // Single centered Liquid Glass storefront card: Steam
            VStack(spacing: 22) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill((model.isSteamRunning ? Color.green : Color.cyan).opacity(0.18))
                            .frame(width: 74, height: 74)
                        Image(systemName: model.isSteamRunning ? "checkmark.circle.fill" : "play.tv.fill")
                            .font(.system(size: 32, weight: .semibold))
                            .foregroundStyle(model.isSteamRunning ? .green : .cyan)
                    }

                    HStack(spacing: 10) {
                        Text(s.t(.steamGamingMode))
                            .font(.system(size: 26, weight: .bold, design: .rounded))

                        if model.isSteamRunning {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(Color.green)
                                    .frame(width: 7, height: 7)
                                Text(s.t(.running))
                                    .font(.caption.weight(.bold))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.2), in: Capsule())
                            .foregroundStyle(.green)
                        }
                    }

                    Text(steamInstalled ? s.t(.steamSubtitleInstalled) : s.t(.steamSubtitleNotInstalled))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                // Active global configuration summary pills
                HStack(spacing: 8) {
                    statusPill(model.settings.defaultBackend.rawValue.uppercased(), color: .cyan)
                    if model.settings.fpsCap != .unlimited {
                        statusPill("\(s.t(.fpsCapBadge)) \(model.settings.fpsCap.rawValue) FPS", color: .blue)
                    }
                    statusPill(
                        model.settings.autoSyncSteamLaunchOptions ? s.t(.autoCompatOn) : s.t(.autoCompatOff),
                        color: model.settings.autoSyncSteamLaunchOptions ? .green : .secondary
                    )
                    if model.settings.effectiveMetalHUD {
                        statusPill(s.t(.metalFPSHUDOn), color: .green)
                    }
                }

                if let installProgress = model.steamInstallProgress {
                    VStack(spacing: 6) {
                        ProgressView(value: installProgress.fractionCompleted, total: 1.0)
                            .progressViewStyle(.linear)
                            .tint(.cyan)
                        Text(installProgress.message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: 380)
                }

                // Primary action button: Start Steam when idle, Running + Stop Steam when active
                if model.isSteamRunning {
                    Button {
                        model.stopSteam()
                    } label: {
                        HStack(spacing: 10) {
                            if model.isStoppingSteam {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "stop.fill")
                            }
                            Text(s.t(.stopSteam))
                                .font(.headline.weight(.bold))
                        }
                        .frame(minWidth: 230)
                        .padding(.vertical, 10)
                    }
                    .liquidGlassProminentButtonStyle(tint: .red)
                    .controlSize(.large)
                    .disabled(model.isStoppingSteam)
                } else {
                    Button {
                        Task { await model.startSteam() }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "play.fill")
                            Text(s.t(.startSteam))
                                .font(.headline.weight(.bold))
                        }
                        .frame(minWidth: 230)
                        .padding(.vertical, 10)
                    }
                    .liquidGlassProminentButtonStyle(tint: .cyan)
                    .controlSize(.large)
                    .disabled(model.steamInstallProgress != nil)
                }
            }
            .padding(.horizontal, 42)
            .padding(.vertical, 34)
            .frame(maxWidth: 530)
            .liquidGlassSurface(cornerRadius: 28)

            if let banner = model.statusBanner {
                Text(banner)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: 520)
                    .padding(.top, 14)
            }

            Spacer()

            // Bottom controller legend (floating Liquid Glass bar)
            HStack(spacing: 18) {
                gamepadPrompt("A", model.isSteamRunning ? s.t(.promptStopSteam) : s.t(.promptStartSteam))
                gamepadPrompt("X", s.t(.promptSettings))
                gamepadPrompt("RB", s.t(.promptDebugHUD))
                Spacer()
                Text("HUD: \(s.cornerName(model.settings.hudCorner))")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .liquidGlassCapsule()
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder
    private func topToolbar(_ result: BootstrapResult) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "gamecontroller.fill")
                    .font(.title3)
                    .foregroundStyle(.cyan)
                Text("ALLOYPLAY")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .tracking(2.2)
            }
            .fixedSize()

            LiquidGlassGroup(spacing: 8) {
                Text("Wine \(result.manifest.wineVersion)")
                    .font(.caption.monospaced())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .liquidGlassCapsule()
                    .foregroundStyle(.secondary)

                HStack(spacing: 6) {
                    Circle()
                        .fill(model.gamepadNavigator.connectedControllerNames.isEmpty ? Color.secondary : Color.green)
                        .frame(width: 7, height: 7)
                    Text(model.gamepadNavigator.connectedControllerNames.first ?? s.t(.noGamepad))
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .frame(maxWidth: 165)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .liquidGlassCapsule()
            }

            Spacer(minLength: 8)

            LiquidGlassGroup(spacing: 8) {
                // Language Switcher (default EN, supports EN / 简中 / 繁中 / VN / ES)
                Menu {
                    ForEach(AppLanguage.allCases, id: \.self) { lang in
                        Button {
                            model.setLanguage(lang)
                        } label: {
                            HStack {
                                Text(lang.nativeDisplayName)
                                if model.settings.language == lang {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "globe")
                        Text(model.settings.language.shortCode)
                            .font(.caption.monospaced().weight(.semibold))
                    }
                }
                .menuStyle(.button)
                .liquidGlassSecondaryButtonStyle()
                .fixedSize()

                // Dark / Light Mode quick toggle
                Button {
                    model.toggleDarkLightMode()
                } label: {
                    Image(systemName: model.settings.appearance == .light ? "sun.max.fill" : "moon.stars.fill")
                        .font(.caption.weight(.semibold))
                }
                .liquidGlassSecondaryButtonStyle()

                // Debug Telemetry HUD toggle
                Button {
                    model.setDebugMode(!model.settings.debugMode)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                        Text(debugToggleLabel)
                            .font(.caption.monospaced())
                    }
                }
                .liquidGlassSecondaryButtonStyle(tint: model.settings.debugMode ? .green : nil)
                .foregroundStyle(model.settings.debugMode ? .green : .primary)

                // Global Game Settings button
                Button {
                    model.showingGlobalSettings = true
                } label: {
                    Label(s.t(.gameSettings), systemImage: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                }
                .liquidGlassSecondaryButtonStyle()
            }
        }
    }

    private var debugToggleLabel: String {
        if model.settings.debugMode {
            if let temp = model.telemetry.socTemperatureCelsius {
                return String(format: "%@ · %.0f°C", s.t(.debugHUDOn), temp)
            }
            return s.t(.debugHUDOn)
        }
        return s.t(.debugHUDOff)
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
                .background(.primary.opacity(0.14), in: Capsule())
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Text(s.t(.setupInterrupted))
                .font(.title2.bold())
            Text(message)
                .font(.callout)
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 480)
            Button(s.t(.retryCDNFetch)) {
                Task { await model.ensureRuntimeReady(force: false) }
            }
            .liquidGlassProminentButtonStyle(tint: .cyan)
        }
        .padding(36)
        .liquidGlassSurface(cornerRadius: 24)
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
    @Published var appearance: AppAppearance
    @Published var language: AppLanguage
    @Published var fpsCap: FPSCap

    init(settings: AlloyPlaySettings) {
        self.defaultBackend = settings.defaultBackend
        self.autoSyncSteamLaunchOptions = settings.autoSyncSteamLaunchOptions
        self.debugMode = settings.debugMode
        self.enableMetalHUD = settings.enableMetalHUD
        self.hudCorner = settings.hudCorner
        self.appearance = settings.appearance
        self.language = settings.language
        self.fpsCap = settings.fpsCap
    }

    func toSettings() -> AlloyPlaySettings {
        AlloyPlaySettings(
            debugMode: debugMode,
            hudCorner: hudCorner,
            defaultBackend: defaultBackend,
            autoSyncSteamLaunchOptions: autoSyncSteamLaunchOptions,
            enableMetalHUD: enableMetalHUD,
            appearance: appearance,
            language: language,
            fpsCap: fpsCap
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

    private var s: AlloyPlayStrings { AlloyPlayStrings(draft.language) }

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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.t(.gameSettings))
                            .font(.title3.bold())
                        Text(s.t(.gameSettingsSubtitle))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(s.t(.close)) { onDismiss() }
                        .liquidGlassSecondaryButtonStyle()
                }

                Divider()

                // Graphics Backend
                VStack(alignment: .leading, spacing: 8) {
                    Text(s.t(.graphicsBackend))
                        .font(.subheadline.weight(.semibold))

                    Picker("", selection: $draft.defaultBackend) {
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

                // Global FPS Cap (thermal control)
                VStack(alignment: .leading, spacing: 8) {
                    Text(s.t(.fpsCapTitle))
                        .font(.subheadline.weight(.semibold))

                    Picker("", selection: $draft.fpsCap) {
                        Text(s.t(.fpsUnlimited)).tag(FPSCap.unlimited)
                        Text("30 FPS").tag(FPSCap.fps30)
                        Text("60 FPS").tag(FPSCap.fps60)
                        Text("120 FPS").tag(FPSCap.fps120)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: .infinity)
                }

                // Appearance + Language row
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.t(.appearanceTitle))
                            .font(.subheadline.weight(.semibold))
                        Picker("", selection: $draft.appearance) {
                            Text(s.t(.themeDark)).tag(AppAppearance.dark)
                            Text(s.t(.themeLight)).tag(AppAppearance.light)
                            Text(s.t(.themeSystem)).tag(AppAppearance.system)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(s.t(.languageTitle))
                            .font(.subheadline.weight(.semibold))
                        Picker("", selection: $draft.language) {
                            ForEach(AppLanguage.allCases, id: \.self) { lang in
                                Text(lang.nativeDisplayName).tag(lang)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(width: 170)
                }

                // Global switches card
                VStack(alignment: .leading, spacing: 12) {
                    settingToggleRow(
                        title: s.t(.autoCompatTitle),
                        subtitle: s.t(.autoCompatDesc),
                        isOn: $draft.autoSyncSteamLaunchOptions
                    )

                    Divider()

                    settingToggleRow(
                        title: s.t(.debugHUDTitle),
                        subtitle: s.t(.debugHUDDesc),
                        isOn: $draft.debugMode
                    )

                    Divider()

                    settingToggleRow(
                        title: s.t(.alwaysMetalHUDTitle),
                        subtitle: s.t(.alwaysMetalHUDDesc),
                        isOn: $draft.enableMetalHUD
                    )
                }
                .padding(14)
                .liquidGlassSurface(cornerRadius: 16)

                // HUD Corner selector
                VStack(alignment: .leading, spacing: 8) {
                    Text(s.t(.hudCornerTitle))
                        .font(.subheadline.weight(.semibold))

                    Picker("", selection: $draft.hudCorner) {
                        ForEach(HUDCorner.allCases, id: \.self) { corner in
                            Text(s.cornerName(corner)).tag(corner)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: .infinity)
                }

                Divider()

                // Footer actions
                HStack(spacing: 10) {
                    Button(s.t(.installRedist)) {
                        onInstallRedist()
                    }
                    .liquidGlassSecondaryButtonStyle()

                    if isSteamRunning {
                        Button(s.t(.stopWine)) {
                            onStopWine()
                        }
                        .liquidGlassSecondaryButtonStyle(tint: .red)
                    }

                    Spacer()

                    Button(s.t(.saveSettings)) {
                        onSave(draft.toSettings())
                    }
                    .liquidGlassProminentButtonStyle(tint: .cyan)
                }
            }
            .padding(24)
        }
        .frame(width: 550, height: 610)
        .applyAppAppearance(draft.appearance)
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
        case .dxmt: return s.t(.backendDXMTDesc)
        case .dxvk: return s.t(.backendDXVKDesc)
        case .d3dmetal: return hasLocalD3DMetal ? s.t(.backendD3DMetalFoundDesc) : s.t(.backendD3DMetalMissingDesc)
        case .wined3d: return s.t(.backendWineD3DDesc)
        }
    }
}
