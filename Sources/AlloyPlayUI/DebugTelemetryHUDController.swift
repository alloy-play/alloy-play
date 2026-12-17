import AppKit
import SwiftUI
import AlloyPlayCore

/// Shared observable state rendered inside the floating corner Debug Telemetry HUD popup.
@MainActor
public final class DebugHUDState: ObservableObject {
    @Published public var snapshot: SystemTelemetrySnapshot = SystemTelemetrySnapshot()
    @Published public var activeBackendLabel: String = "DXMT"
    @Published public var activeFlagsLabel: String = ""
    @Published public var metalHUDEnabled: Bool = true
    @Published public var displayRefreshHz: Int = 60
    @Published public var corner: HUDCorner = .topRight
    @Published public var appearance: AppAppearance = .dark
    @Published public var language: AppLanguage = .en

    public var onCycleCorner: (() -> Void)?
    public var onClose: (() -> Void)?
    public var onForceKillGame: (() -> Void)?

    public init() {
        self.displayRefreshHz = Self.detectDisplayRefreshRate()
    }

    private static func detectDisplayRefreshRate() -> Int {
        if let screen = NSScreen.main {
            let hz = screen.maximumFramesPerSecond
            if hz > 0 { return hz }
        }
        return 60
    }
}

/// Manages a floating, non-activating macOS `NSPanel` pinned to a screen corner so the user
/// can watch live Apple Silicon temperature (°C), CPU, RAM, Metal FPS HUD status, and active
/// Wine game stats while gaming without ever stealing focus from the game window.
@MainActor
public final class DebugTelemetryHUDController {
    private var panel: NSPanel?
    private let state: DebugHUDState

    public init(state: DebugHUDState) {
        self.state = state
    }

    public var isVisible: Bool {
        panel?.isVisible ?? false
    }

    public func setVisible(_ visible: Bool, corner: HUDCorner) {
        state.corner = corner
        panel?.appearance = nsAppearance(for: state.appearance)
        if visible {
            show(at: corner)
        } else {
            hide()
        }
    }

    public func reposition(to corner: HUDCorner) {
        state.corner = corner
        guard let panel else { return }
        panel.appearance = nsAppearance(for: state.appearance)
        applyFrame(to: panel, corner: corner)
    }

    public func show(at corner: HUDCorner) {
        state.corner = corner
        if let existing = panel {
            existing.appearance = nsAppearance(for: state.appearance)
            applyFrame(to: existing, corner: corner)
            existing.orderFrontRegardless()
            return
        }

        let panelSize = NSSize(width: 324, height: 234)
        let newPanel = NSPanel(
            contentRect: NSRect(origin: .zero, size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.title = "AlloyPlay Debug HUD"
        newPanel.isFloatingPanel = true
        newPanel.level = .statusBar
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.isMovableByWindowBackground = true
        newPanel.hidesOnDeactivate = false
        newPanel.becomesKeyOnlyIfNeeded = true
        newPanel.appearance = nsAppearance(for: state.appearance)

        let hosting = NSHostingView(rootView: DebugTelemetryHUDView(state: state))
        hosting.sizingOptions = [.intrinsicContentSize]
        let fitting = hosting.fittingSize
        let resolvedSize = NSSize(width: 324, height: max(214, fitting.height))
        newPanel.setContentSize(resolvedSize)
        hosting.frame = NSRect(origin: .zero, size: resolvedSize)
        newPanel.contentView = hosting

        applyFrame(to: newPanel, corner: corner)
        newPanel.orderFrontRegardless()
        self.panel = newPanel
    }

    public func hide() {
        panel?.orderOut(nil)
    }

    private func applyFrame(to panel: NSPanel, corner: HUDCorner) {
        let screenFrame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = panel.frame.size
        let margin: CGFloat = 16

        let origin: NSPoint
        switch corner {
        case .topRight:
            origin = NSPoint(
                x: screenFrame.maxX - size.width - margin,
                y: screenFrame.maxY - size.height - margin
            )
        case .topLeft:
            origin = NSPoint(
                x: screenFrame.minX + margin,
                y: screenFrame.maxY - size.height - margin
            )
        case .bottomRight:
            origin = NSPoint(
                x: screenFrame.maxX - size.width - margin,
                y: screenFrame.minY + margin
            )
        case .bottomLeft:
            origin = NSPoint(
                x: screenFrame.minX + margin,
                y: screenFrame.minY + margin
            )
        }

        panel.setFrameOrigin(origin)
    }
}

struct DebugTelemetryHUDView: View {
    @ObservedObject var state: DebugHUDState
    @Environment(\.colorScheme) private var colorScheme

    private var s: AlloyPlayStrings { AlloyPlayStrings(state.language) }
    private var palette: AlloyPlayPalette { AlloyPlayPalette(colorScheme) }

    var body: some View {
        let p = palette
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(tempColor(p))
                    .frame(width: 8, height: 8)

                Text(s.t(.hudHeader))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(p.accent)

                Spacer()

                Text(state.metalHUDEnabled ? "MTL FPS: ON" : "MTL FPS: OFF")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(
                        (state.metalHUDEnabled ? p.positive : p.secondaryText).opacity(p.isDark ? 0.22 : 0.16),
                        in: Capsule()
                    )
                    .overlay(
                        Capsule().strokeBorder((state.metalHUDEnabled ? p.positive : p.secondaryText).opacity(0.35), lineWidth: 0.6)
                    )
                    .foregroundStyle(state.metalHUDEnabled ? p.positive : p.secondaryText)

                Button {
                    state.onCycleCorner?()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(p.secondaryText)
                }
                .buttonStyle(.plain)

                Button {
                    state.onClose?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(p.secondaryText)
                }
                .buttonStyle(.plain)
            }

            Divider().overlay(p.hairlineBorder)

            HStack(spacing: 8) {
                metricTile(
                    label: s.t(.hudSocTemp),
                    value: formattedTemp,
                    sublabel: tempSublabel,
                    accent: tempColor(p),
                    palette: p
                )

                metricTile(
                    label: s.t(.hudCpuLoad),
                    value: String(format: "%.0f%%", state.snapshot.cpuUsagePercent),
                    sublabel: "\(state.displayRefreshHz) Hz",
                    accent: cpuColor(p),
                    palette: p
                )

                metricTile(
                    label: s.t(.hudMemory),
                    value: String(format: "%.1fG", state.snapshot.memoryUsedGB),
                    sublabel: String(format: "/ %.0f GB", state.snapshot.memoryTotalGB),
                    accent: p.accent,
                    palette: p
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                if let primaryGame = state.snapshot.activeWineGames.first {
                    HStack(spacing: 6) {
                        Text(s.t(.hudGame))
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(p.secondaryText)
                        Text(primaryGame.name)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(p.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(s.t(.hudKill)) {
                            state.onForceKillGame?()
                        }
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(p.danger.opacity(0.20), in: Capsule())
                        .foregroundStyle(p.danger)
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Text(String(format: "CPU %.0f%%", primaryGame.cpuPercent))
                        Text("•")
                        Text(String(format: "%.0f MB", primaryGame.memoryMB))
                        Text("•")
                        Text(state.activeBackendLabel)
                            .foregroundStyle(p.accent)
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(p.secondaryText)
                } else {
                    HStack(spacing: 6) {
                        Text(s.t(.hudPipeline))
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(p.secondaryText)
                        Text("\(state.activeBackendLabel) • Steam \(state.snapshot.isSteamRunning ? s.t(.hudRunning) : s.t(.hudIdle))")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(p.primaryText)
                        Spacer()
                    }
                    Text(state.metalHUDEnabled ? s.t(.hudMetalHintOn) : s.t(.hudMetalHintOff))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(p.secondaryText)
                        .lineLimit(2)
                }

                if !state.activeFlagsLabel.isEmpty {
                    Text(state.activeFlagsLabel)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(p.warning)
                        .lineLimit(1)
                }
            }
            .padding(8)
            .background(p.subtleFill, in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(p.hairlineBorder, lineWidth: 0.6)
            )
        }
        .padding(12)
        .frame(width: 324)
        .background(
            BehindWindowBlurView(appearance: state.appearance, alpha: 0.84)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        )
        .liquidGlassSurface(
            cornerRadius: 16,
            tint: p.isDark ? Color.black.opacity(0.24) : Color.white.opacity(0.26)
        )
        .background(WindowTransparencyConfigurator(appearance: state.appearance))
        .applyAppAppearance(state.appearance)
    }

    private func metricTile(
        label: String,
        value: String,
        sublabel: String,
        accent: Color,
        palette p: AlloyPlayPalette
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(p.secondaryText)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 15.5, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
            Text(sublabel)
                .font(.system(size: 9, weight: .medium, design: .monospaced))
                .foregroundStyle(p.secondaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(p.subtleFill, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(p.hairlineBorder, lineWidth: 0.6)
        )
    }

    private var formattedTemp: String {
        if let temp = state.snapshot.socTemperatureCelsius {
            return String(format: "%.1f°C", temp)
        }
        return state.snapshot.thermalState.rawValue
    }

    private var tempSublabel: String {
        if let peak = state.snapshot.peakTemperatureCelsius {
            return String(format: "Peak %.0f°C", peak)
        }
        return state.snapshot.thermalState.rawValue
    }

    private func tempColor(_ p: AlloyPlayPalette) -> Color {
        if let temp = state.snapshot.socTemperatureCelsius {
            if temp >= 82 { return p.danger }
            if temp >= 68 { return p.warning }
            return p.positive
        }
        switch state.snapshot.thermalState {
        case .nominal: return p.positive
        case .fair: return p.warning
        case .serious: return p.warning
        case .critical: return p.danger
        }
    }

    private func cpuColor(_ p: AlloyPlayPalette) -> Color {
        state.snapshot.cpuUsagePercent >= 85 ? p.warning : p.primaryText
    }
}
