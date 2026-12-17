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
    @Published public var library: [SteamLibraryGame] = []
    @Published public var selectedGameIndex: Int = 0
    @Published public var profiles: [Int: GameLaunchProfile] = [:]
    @Published public var settings: AlloyPlaySettings
    @Published public var statusBanner: String?
    @Published public var isSteamRunning: Bool = false
    @Published public var settingsSheetGame: SteamLibraryGame?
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
        self.profiles = profileStore.loadProfiles()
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

    public var selectedGame: SteamLibraryGame? {
        guard !library.isEmpty else { return nil }
        let idx = max(0, min(selectedGameIndex, library.count - 1))
        return library[idx]
    }

    public func profile(for game: SteamLibraryGame) -> GameLaunchProfile {
        if let existing = profiles[game.manifest.appID] {
            return existing
        }
        return GameLaunchProfile(
            appID: game.manifest.appID,
            backend: game.compat.recommendedBackend
        )
    }

    public func saveProfile(_ profile: GameLaunchProfile) {
        profiles[profile.appID] = profile
        try? profileStore.saveProfile(profile)
        updateHUDPipelineLabels()
    }

    public func setDebugMode(_ enabled: Bool) {
        settings.debugMode = enabled
        try? profileStore.saveSettings(settings)
        syncHUDVisibility()
    }

    public func cycleHUDCorner() {
        let all = HUDCorner.allCases
        if let idx = all.firstIndex(of: settings.hudCorner) {
            settings.hudCorner = all[(idx + 1) % all.count]
        } else {
            settings.hudCorner = .topRight
        }
        try? profileStore.saveSettings(settings)
        hudController.reposition(to: settings.hudCorner)
    }

    public func refreshLibraryAndStatus() {
        gamepadNavigator.refreshAndBindControllers()
        steamStatus = steamManager.status(inPrefix: "default")
        library = steamManager.installedGameLibrary(inPrefix: "default")
        if selectedGameIndex >= library.count {
            selectedGameIndex = max(0, library.count - 1)
        }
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
            refreshLibraryAndStatus()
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
            refreshLibraryAndStatus()
            statusBanner = "Steam installed cleanly. Ready to launch Gaming Mode."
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
                disableCEFGPU: false,
                backend: settings.defaultBackend,
                enableMetalHUD: settings.debugMode
            )
            let process = try steamManager.launchSteam(inPrefix: "default", options: options)
            isSteamRunning = true
            statusBanner = settings.debugMode
                ? "Launching Steam Big Picture (-gamepadui) with Debug Mode & Metal FPS HUD..."
                : "Launching Steam Big Picture (-gamepadui) on \(settings.defaultBackend.rawValue.uppercased())..."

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
                    self?.refreshLibraryAndStatus()
                }
            }
        } catch {
            statusBanner = "Failed to launch Steam: \(error.localizedDescription)"
        }
    }

    public func launchSelectedGame() {
        guard let game = selectedGame else {
            Task { await launchSteamGamingMode() }
            return
        }
        launchGame(game)
    }

    public func launchGame(_ game: SteamLibraryGame) {
        let profile = profile(for: game)
        do {
            let result = try steamManager.launchGame(
                appID: game.manifest.appID,
                inPrefix: "default",
                profile: profile,
                compat: game.compat,
                debugMode: settings.debugMode
            )
            isSteamRunning = true
            debugHUDState.lastLaunchedGameName = game.manifest.name
            debugHUDState.activeBackendLabel = result.backend.rawValue.uppercased()
            debugHUDState.activeFlagsLabel = result.appliedArguments.joined(separator: " ")
            debugHUDState.metalHUDEnabled = result.metalHUDEnabled

            let flagsText = result.appliedArguments.isEmpty
                ? "no extra flags"
                : result.appliedArguments.joined(separator: " ")
            let hudText = result.metalHUDEnabled ? " + Metal FPS HUD" : ""
            statusBanner = "Launching \(game.manifest.name) via \(result.backend.rawValue.uppercased()) (\(flagsText))\(hudText)..."
        } catch {
            statusBanner = "Failed to launch \(game.manifest.name): \(error.localizedDescription)"
        }
    }

    public func runCommonRedistInstall() {
        statusBanner = "Checking & installing Windows DirectX/VC++ redistributables in background..."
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

    public func moveSelection(by delta: Int) {
        guard !library.isEmpty else { return }
        let next = (selectedGameIndex + delta + library.count) % library.count
        selectedGameIndex = next
        updateHUDPipelineLabels()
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
            case .moveLeft:
                if self.settingsSheetGame == nil { self.moveSelection(by: -1) }
            case .moveRight:
                if self.settingsSheetGame == nil { self.moveSelection(by: 1) }
            case .moveUp, .moveDown:
                break
            case .confirm:
                if self.settingsSheetGame == nil { self.launchSelectedGame() }
            case .back:
                if self.settingsSheetGame != nil {
                    self.settingsSheetGame = nil
                }
            case .gameSettings:
                if let game = self.selectedGame {
                    self.settingsSheetGame = game
                }
            case .launchSteamBigPicture:
                Task { await self.launchSteamGamingMode() }
            case .toggleDebugHUD:
                self.setDebugMode(!self.settings.debugMode)
            }
        }
    }

    private func syncHUDVisibility() {
        updateHUDPipelineLabels()
        hudController.setVisible(settings.debugMode, corner: settings.hudCorner)
    }

    private func updateHUDPipelineLabels() {
        if let game = selectedGame {
            let p = profile(for: game)
            debugHUDState.activeBackendLabel = p.backend.rawValue.uppercased()
            debugHUDState.activeFlagsLabel = p.resolvedLaunchArguments(compat: game.compat).joined(separator: " ")
            debugHUDState.metalHUDEnabled = p.resolvedMetalHUD(debugMode: settings.debugMode)
        } else {
            debugHUDState.activeBackendLabel = settings.defaultBackend.rawValue.uppercased()
            debugHUDState.activeFlagsLabel = ""
            debugHUDState.metalHUDEnabled = settings.debugMode
        }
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
                gamingModeShellView(result)
            case .failed(let message):
                errorView(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            backgroundLayer
        }
        .clipped()
        .foregroundStyle(.white)
        .focusable()
        .focused($isRootFocused)
        .onKeyPress(.leftArrow) {
            model.moveSelection(by: -1)
            return .handled
        }
        .onKeyPress(.rightArrow) {
            model.moveSelection(by: 1)
            return .handled
        }
        .onKeyPress(.return) {
            model.launchSelectedGame()
            return .handled
        }
        .onKeyPress(.escape) {
            if model.settingsSheetGame != nil {
                model.settingsSheetGame = nil
                return .handled
            }
            return .ignored
        }
        .sheet(item: $model.settingsSheetGame) { game in
            GameSettingsSheetView(
                game: game,
                initialProfile: model.profile(for: game),
                debugMode: model.settings.debugMode,
                hasLocalD3DMetal: model.hasLocalD3DMetal,
                onSave: { updated in
                    model.saveProfile(updated)
                    model.settingsSheetGame = nil
                },
                onInstallRedist: {
                    model.runCommonRedistInstall()
                },
                onDismiss: {
                    model.settingsSheetGame = nil
                }
            )
        }
        .task {
            isRootFocused = true
            await model.ensureRuntimeReady()
        }
    }

    @ViewBuilder
    private var backgroundLayer: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(
                    colors: [Color(red: 0.05, green: 0.08, blue: 0.13), Color(red: 0.02, green: 0.03, blue: 0.06)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                if let heroURL = model.selectedGame?.artwork.heroURL,
                   let nsImage = NSImage(contentsOf: heroURL) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .opacity(0.32)
                        .blur(radius: 8)
                        .transition(.opacity)
                        .id(heroURL.path)
                }

                LinearGradient(
                    colors: [
                        Color.black.opacity(0.45),
                        Color(red: 0.03, green: 0.05, blue: 0.09).opacity(0.84),
                        Color(red: 0.02, green: 0.03, blue: 0.06).opacity(0.97)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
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

    private func gamingModeShellView(_ result: BootstrapResult) -> some View {
        VStack(spacing: 0) {
            topStatusBar(result)
                .padding(.horizontal, 28)
                .padding(.top, 18)
                .padding(.bottom, 12)

            if let installProgress = model.steamInstallProgress {
                VStack(spacing: 6) {
                    ProgressView(value: installProgress.fractionCompleted, total: 1.0)
                        .progressViewStyle(.linear)
                        .tint(.cyan)
                    Text(installProgress.message)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 12)
            }

            if let selected = model.selectedGame {
                selectedGameHeroPanel(selected)
                    .padding(.horizontal, 28)
                    .padding(.top, 6)
            } else {
                emptyLibraryPanel
                    .padding(.horizontal, 28)
                    .padding(.top, 20)
            }

            Spacer(minLength: 14)

            if !model.library.isEmpty {
                libraryCarouselSection
                    .padding(.bottom, 12)
            }

            if let banner = model.statusBanner {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(.cyan)
                    Text(banner)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 28)
                .padding(.bottom, 10)
            }

            bottomPromptBar
        }
    }

    private func topStatusBar(_ result: BootstrapResult) -> some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "gamecontroller.fill")
                    .font(.title3)
                    .foregroundStyle(.cyan)
                Text("ALLOYPLAY")
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .tracking(2.5)
            }

            Text("Wine \(result.manifest.wineVersion) · DXMT")
                .font(.caption.monospaced())
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.white.opacity(0.08), in: Capsule())
                .foregroundStyle(.white.opacity(0.8))

            // Gamepad pill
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

            // Debug Mode HUD Toggle (flag)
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
                    (model.settings.debugMode ? Color.green : Color.white).opacity(model.settings.debugMode ? 0.22 : 0.08),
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
            .help("Toggle floating corner Debug Telemetry HUD (Temp, CPU, RAM, Metal FPS HUD)")

            Button {
                Task { await model.launchSteamGamingMode() }
            } label: {
                Label(
                    model.isSteamRunning ? "Steam Running" : "Steam Big Picture",
                    systemImage: "tv"
                )
                .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .tint(.cyan)

            Button {
                model.refreshLibraryAndStatus()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .help("Rescan Steam library & controllers")

            if model.isSteamRunning {
                Button {
                    model.forceStopWine()
                } label: {
                    Image(systemName: "power")
                        .font(.caption.weight(.bold))
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .help("Stop all Wine processes")
            }
        }
    }

    private var debugToggleLabel: String {
        if model.settings.debugMode {
            if let temp = model.telemetry.socTemperatureCelsius {
                return String(format: "Debug HUD ON · %.0f°C", temp)
            }
            return "Debug HUD ON"
        }
        return "Debug HUD OFF"
    }

    private func selectedGameHeroPanel(_ game: SteamLibraryGame) -> some View {
        let profile = model.profile(for: game)
        let resolvedArgs = profile.resolvedLaunchArguments(compat: game.compat)
        let hudOn = profile.resolvedMetalHUD(debugMode: model.settings.debugMode)

        return HStack(alignment: .bottom, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                if let logoURL = game.artwork.logoURL, let nsLogo = NSImage(contentsOf: logoURL) {
                    Image(nsImage: nsLogo)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 340, maxHeight: 96, alignment: .leading)
                } else {
                    Text(game.manifest.name)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .lineLimit(2)
                }

                // Auto-Compat Badges Row
                HStack(spacing: 8) {
                    compatBadge(game.compat.rating)

                    ForEach(game.compat.badges, id: \.self) { badge in
                        Text(badge)
                            .font(.caption2.monospaced().weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(.white.opacity(0.11), in: Capsule())
                    }

                    Text(profile.backend.rawValue.uppercased())
                        .font(.caption2.monospaced().weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.cyan.opacity(0.22), in: Capsule())
                        .foregroundStyle(.cyan)

                    if hudOn {
                        Text("MTL FPS HUD")
                            .font(.caption2.monospaced().weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.green.opacity(0.2), in: Capsule())
                            .foregroundStyle(.green)
                    }
                }

                if let firstNote = game.compat.notes.first {
                    Text(firstNote)
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: 620, alignment: .leading)
                        .lineLimit(2)
                }

                HStack(spacing: 14) {
                    Button {
                        model.launchGame(game)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                            Text("PLAY")
                                .fontWeight(.bold)
                            if !resolvedArgs.isEmpty {
                                Text("(\(resolvedArgs.joined(separator: " ")))")
                                    .font(.caption.monospaced())
                                    .opacity(0.85)
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.large)

                    Button {
                        model.settingsSheetGame = game
                    } label: {
                        Label("Game Settings", systemImage: "slider.horizontal.3")
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }

            Spacer()

            if let size = game.manifest.sizeOnDisk, size > 0 {
                VStack(alignment: .trailing, spacing: 4) {
                    Text("APP ID \(String(game.manifest.appID))")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.white.opacity(0.55))
                    Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                        .font(.callout.monospaced().weight(.semibold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(12)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(24)
        .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 20))
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(.white.opacity(0.1), lineWidth: 1)
        )
    }

    private var libraryCarouselSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("INSTALLED LIBRARY (\(model.library.count))")
                    .font(.caption.monospaced().weight(.bold))
                    .foregroundStyle(.white.opacity(0.65))
                Spacer()
                Text("Auto-Compat active · Use D-Pad / Arrow keys")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.5))
            }
            .padding(.horizontal, 28)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        ForEach(Array(model.library.enumerated()), id: \.element.id) { index, game in
                            let isSelected = index == model.selectedGameIndex
                            GameCapsuleCard(game: game, isSelected: isSelected)
                                .id(game.id)
                                .onTapGesture {
                                    if isSelected {
                                        model.launchGame(game)
                                    } else {
                                        model.selectedGameIndex = index
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, 28)
                    .padding(.vertical, 10)
                }
                .onChange(of: model.selectedGameIndex) { _, newIndex in
                    if newIndex >= 0, newIndex < model.library.count {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(model.library[newIndex].id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var emptyLibraryPanel: some View {
        let steamInstalled = model.steamStatus?.isInstalled ?? false
        return VStack(spacing: 16) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 42))
                .foregroundStyle(.cyan.opacity(0.8))

            Text(steamInstalled ? "No Steam Games Installed Yet" : "Steam Client Ready to Install")
                .font(.title2.bold())

            Text(
                steamInstalled
                    ? "Open Steam Big Picture to sign in and download Windows games. AlloyPlay will automatically detect each game's engine and optimal flags."
                    : "Click below to fetch Steam from Valve's CDN and launch Steam Gaming Mode (-gamepadui)."
            )
            .font(.callout)
            .foregroundStyle(.white.opacity(0.75))
            .multilineTextAlignment(.center)
            .frame(maxWidth: 520)

            Button(steamInstalled ? "Open Steam Big Picture (-gamepadui)" : "Install & Launch Steam") {
                Task { await model.launchSteamGamingMode() }
            }
            .buttonStyle(.borderedProminent)
            .tint(.cyan)
            .controlSize(.large)
        }
        .padding(36)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20))
    }

    private var bottomPromptBar: some View {
        HStack(spacing: 22) {
            gamepadPrompt("A", "Play")
            gamepadPrompt("X", "Game Settings")
            gamepadPrompt("Y", "Steam Big Picture")
            gamepadPrompt("RB", "Toggle Debug HUD")
            Spacer()
            Text("Corner HUD: \(model.settings.hudCorner.rawValue)")
                .font(.caption2.monospaced())
                .foregroundStyle(.white.opacity(0.55))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 10)
        .background(.black.opacity(0.5))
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

    private func compatBadge(_ rating: CompatibilityRating) -> some View {
        let color: Color = {
            switch rating {
            case .verified: return .green
            case .playable: return .cyan
            case .caution: return .orange
            case .unsupported: return .red
            }
        }()

        let icon: String = {
            switch rating {
            case .verified: return "checkmark.seal.fill"
            case .playable: return "play.circle.fill"
            case .caution: return "exclamationmark.triangle.fill"
            case .unsupported: return "xmark.octagon.fill"
            }
        }()

        return Label(rating.rawValue, systemImage: icon)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(color.opacity(0.22), in: Capsule())
            .foregroundStyle(color)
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

private struct GameCapsuleCard: View {
    let game: SteamLibraryGame
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let capsuleURL = game.artwork.capsuleURL, let nsImage = NSImage(contentsOf: capsuleURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 156, height: 220)
                    .clipped()
            } else {
                LinearGradient(
                    colors: [Color(red: 0.14, green: 0.2, blue: 0.3), Color(red: 0.08, green: 0.11, blue: 0.18)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: 156, height: 220)
            }

            LinearGradient(
                colors: [.clear, .black.opacity(0.88)],
                startPoint: .center,
                endPoint: .bottom
            )

            VStack(alignment: .leading, spacing: 4) {
                if !game.compat.autoLaunchArguments.isEmpty {
                    Text(game.compat.autoLaunchArguments.joined(separator: " "))
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.cyan.opacity(0.85), in: Capsule())
                        .foregroundStyle(.black)
                }
                Text(game.manifest.name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
            }
            .padding(10)
        }
        .frame(width: 156, height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(isSelected ? Color.cyan : Color.white.opacity(0.14), lineWidth: isSelected ? 3 : 1)
        )
        .scaleEffect(isSelected ? 1.05 : 0.97)
        .shadow(color: isSelected ? .cyan.opacity(0.35) : .black.opacity(0.4), radius: isSelected ? 14 : 6)
        .animation(.easeOut(duration: 0.16), value: isSelected)
    }
}

@MainActor
private final class GameSettingsDraft: ObservableObject {
    @Published var backend: GraphicsBackend
    @Published var autoCompatEnabled: Bool
    @Published var forceDX11: Bool
    @Published var enableMetalHUD: Bool
    @Published var customLaunchArgs: String

    init(game: SteamLibraryGame, initialProfile: GameLaunchProfile, debugMode: Bool) {
        self.backend = initialProfile.backend
        self.autoCompatEnabled = initialProfile.autoCompatEnabled
        self.forceDX11 = initialProfile.forceDX11Override ?? game.compat.autoLaunchArguments.contains("-dx11")
        self.enableMetalHUD = initialProfile.resolvedMetalHUD(debugMode: debugMode)
        self.customLaunchArgs = initialProfile.customLaunchArgs
    }
}

private struct GameSettingsSheetView: View {
    let game: SteamLibraryGame
    let hasLocalD3DMetal: Bool
    let onSave: (GameLaunchProfile) -> Void
    let onInstallRedist: () -> Void
    let onDismiss: () -> Void

    @StateObject private var draft: GameSettingsDraft

    init(
        game: SteamLibraryGame,
        initialProfile: GameLaunchProfile,
        debugMode: Bool,
        hasLocalD3DMetal: Bool,
        onSave: @escaping (GameLaunchProfile) -> Void,
        onInstallRedist: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.game = game
        self.hasLocalD3DMetal = hasLocalD3DMetal
        self.onSave = onSave
        self.onInstallRedist = onInstallRedist
        self.onDismiss = onDismiss
        _draft = StateObject(wrappedValue: GameSettingsDraft(
            game: game,
            initialProfile: initialProfile,
            debugMode: debugMode
        ))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.manifest.name)
                        .font(.title3.bold())
                    Text("AppID \(String(game.manifest.appID)) • \(game.compat.engine.rawValue) • \(game.compat.architecture.rawValue)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Close") { onDismiss() }
                    .buttonStyle(.bordered)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Graphics Backend")
                    .font(.headline)
                Picker("Backend", selection: $draft.backend) {
                    Text("DXMT (Recommended)").tag(GraphicsBackend.dxmt)
                    Text("DXVK + MoltenVK").tag(GraphicsBackend.dxvk)
                    Text(hasLocalD3DMetal ? "D3DMetal (Local GPTK)" : "D3DMetal (Not Installed)").tag(GraphicsBackend.d3dmetal)
                    Text("WineD3D").tag(GraphicsBackend.wined3d)
                }
                .pickerStyle(.segmented)
            }

            Toggle("Auto-Compat Detection (auto-apply engine flags)", isOn: $draft.autoCompatEnabled)
            Toggle("Force DirectX 11 (-dx11)", isOn: $draft.forceDX11)
            Toggle("Show Apple Metal Performance HUD (FPS / Frametime)", isOn: $draft.enableMetalHUD)

            VStack(alignment: .leading, spacing: 6) {
                Text("Custom Launch Flags")
                    .font(.subheadline.weight(.semibold))
                TextField("e.g. -windowed -ResX=1280 -ResY=720", text: $draft.customLaunchArgs)
                    .textFieldStyle(.roundedBorder)
            }

            if !game.compat.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Compatibility Notes")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    ForEach(game.compat.notes, id: \.self) { note in
                        Text("• \(note)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            HStack {
                Button("Verify / Install _CommonRedist") {
                    onInstallRedist()
                }
                .buttonStyle(.bordered)

                Spacer()

                Button("Save Profile") {
                    let updated = GameLaunchProfile(
                        appID: game.manifest.appID,
                        backend: draft.backend,
                        forceDX11Override: draft.forceDX11,
                        enableMetalHUDOverride: draft.enableMetalHUD,
                        customLaunchArgs: draft.customLaunchArgs.trimmingCharacters(in: .whitespacesAndNewlines),
                        autoCompatEnabled: draft.autoCompatEnabled
                    )
                    onSave(updated)
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}
