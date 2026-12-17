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

    private let bootstrapper: RuntimeBootstrapper

    public init(bootstrapper: RuntimeBootstrapper = RuntimeBootstrapper()) {
        self.bootstrapper = bootstrapper
        refreshControllers()
    }

    public func refreshControllers() {
        connectedControllers = GCController.controllers().map { $0.vendorName ?? "Controller" }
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
        } catch {
            bootState = .failed(error.localizedDescription)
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
        VStack(spacing: 18) {
            Text("ALLOYPLAY GAMING MODE")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .tracking(3)

            Text("Wine \(result.manifest.wineVersion)  •  DXMT \(result.manifest.dxmtVersion)")
                .font(.callout.monospaced())
                .foregroundStyle(.cyan)

            Text("Controllers connected: \(model.connectedControllers.count)")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))

            HStack(spacing: 14) {
                Button("Check CDN Updates") {
                    Task { await model.ensureRuntimeReady(force: false) }
                }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)

                Button("Refresh Controllers") {
                    model.refreshControllers()
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 8)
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
