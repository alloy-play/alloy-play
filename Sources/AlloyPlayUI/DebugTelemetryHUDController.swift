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
        if visible {
            show(at: corner)
        } else {
            hide()
        }
    }

    public func reposition(to corner: HUDCorner) {
        state.corner = corner
        guard let panel else { return }
        applyFrame(to: panel, corner: corner)
    }

    public func show(at corner: HUDCorner) {
        state.corner = corner
        if let existing = panel {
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

    private var s: AlloyPlayStrings { AlloyPlayStrings(state.language) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Circle()
                    .fill(tempColor)
                    .frame(width: 8, height: 8)

                Text(s.t(.hudHeader))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(.cyan)

                Spacer()

                Text(state.metalHUDEnabled ? "MTL FPS: ON" : "MTL FPS: OFF")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        (state.metalHUDEnabled ? Color.green : Color.secondary).opacity(0.22),
                        in: Capsule()
                    )
                    .foregroundStyle(state.metalHUDEnabled ? .green : .secondary)

                Button {
                    state.onCycleCorner?()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                Button {
                    state.onClose?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            Divider().opacity(0.35)

            HStack(spacing: 8) {
                metricTile(
                    label: s.t(.hudSocTemp),
                    value: formattedTemp,
                    sublabel: tempSublabel,
                    accent: tempColor
                )

                metricTile(
                    label: s.t(.hudCpuLoad),
                    value: String(format: "%.0f%%", state.snapshot.cpuUsagePercent),
                    sublabel: "\(state.displayRefreshHz) Hz",
                    accent: cpuColor
                )

                metricTile(
                    label: s.t(.hudMemory),
                    value: String(format: "%.1fG", state.snapshot.memoryUsedGB),
                    sublabel: String(format: "/ %.0f GB", state.snapshot.memoryTotalGB),
                    accent: .cyan
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                if let primaryGame = state.snapshot.activeWineGames.first {
                    HStack(spacing: 6) {
                        Text(s.t(.hudGame))
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text(primaryGame.name)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(s.t(.hudKill)) {
                            state.onForceKillGame?()
                        }
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.red.opacity(0.24), in: Capsule())
                        .foregroundStyle(.red)
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Text(String(format: "CPU %.0f%%", primaryGame.cpuPercent))
                        Text("•")
                        Text(String(format: "%.0f MB", primaryGame.memoryMB))
                        Text("•")
                        Text(state.activeBackendLabel)
                            .foregroundStyle(.cyan)
                    }
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 6) {
                        Text(s.t(.hudPipeline))
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("\(state.activeBackendLabel) • Steam \(state.snapshot.isSteamRunning ? s.t(.hudRunning) : s.t(.hudIdle))")
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        Spacer()
                    }
                    Text(state.metalHUDEnabled ? s.t(.hudMetalHintOn) : s.t(.hudMetalHintOff))
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if !state.activeFlagsLabel.isEmpty {
                    Text(state.activeFlagsLabel)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                }
            }
            .padding(8)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        }
        .padding(12)
        .frame(width: 324)
        .liquidGlassSurface(cornerRadius: 16)
        .applyAppAppearance(state.appearance)
    }

    private func metricTile(label: String, value: String, sublabel: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 15.5, weight: .bold, design: .monospaced))
                .foregroundStyle(accent)
            Text(sublabel)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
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

    private var tempColor: Color {
        if let temp = state.snapshot.socTemperatureCelsius {
            if temp >= 82 { return .red }
            if temp >= 68 { return .orange }
            return .green
        }
        switch state.snapshot.thermalState {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        }
    }

    private var cpuColor: Color {
        state.snapshot.cpuUsagePercent >= 85 ? .orange : .primary
    }
}
