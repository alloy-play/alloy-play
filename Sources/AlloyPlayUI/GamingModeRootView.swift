import SwiftUI
import GameController
import AlloyPlayCore

/// Milestone 3 placeholder shell for AlloyPlay's fullscreen Gaming Mode UI.
@MainActor
public final class ControllerNavigationModel: ObservableObject {
    @Published public var connectedControllers: [String] = []

    public init() {
        refreshControllers()
    }

    public func refreshControllers() {
        connectedControllers = GCController.controllers().map { $0.vendorName ?? "Controller" }
    }
}

public struct GamingModeRootView: View {
    @StateObject private var navigation = ControllerNavigationModel()

    public init() {}

    public var body: some View {
        VStack(spacing: 16) {
            Text("AlloyPlay Gaming Mode")
                .font(.largeTitle.bold())
            Text("Controllers connected: \(navigation.connectedControllers.count)")
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
