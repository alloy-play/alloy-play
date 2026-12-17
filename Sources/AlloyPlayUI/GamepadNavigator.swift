import Foundation
import GameController

public enum GamepadAction: Sendable, Equatable {
    case moveLeft
    case moveRight
    case moveUp
    case moveDown
    case confirm
    case back
    case gameSettings
    case launchSteamBigPicture
    case toggleDebugHUD
}

/// Bridges Apple's `GCController` framework (Xbox, DualSense, Switch Pro, MFi)
/// to AlloyPlay's Gaming Mode UI so users can navigate 100% with a controller.
@MainActor
public final class GamepadNavigator: ObservableObject {
    @Published public private(set) var connectedControllerNames: [String] = []

    public var onAction: ((GamepadAction) -> Void)?

    private nonisolated(unsafe) var connectObserver: NSObjectProtocol?
    private nonisolated(unsafe) var disconnectObserver: NSObjectProtocol?
    private var lastStickFire: Date = .distantPast
    private let stickDebounceInterval: TimeInterval = 0.22

    public init() {
        setupObservers()
        refreshAndBindControllers()
    }

    deinit {
        if let connectObserver {
            NotificationCenter.default.removeObserver(connectObserver)
        }
        if let disconnectObserver {
            NotificationCenter.default.removeObserver(disconnectObserver)
        }
    }

    public func refreshAndBindControllers() {
        let controllers = GCController.controllers()
        connectedControllerNames = controllers.map { $0.vendorName ?? "Controller" }
        for controller in controllers {
            bind(controller)
        }
    }

    private func setupObservers() {
        connectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAndBindControllers()
            }
        }

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshAndBindControllers()
            }
        }
    }

    private func bind(_ controller: GCController) {
        guard let gamepad = controller.extendedGamepad else { return }

        gamepad.dpad.left.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.moveLeft) }
        }
        gamepad.dpad.right.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.moveRight) }
        }
        gamepad.dpad.up.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.moveUp) }
        }
        gamepad.dpad.down.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.moveDown) }
        }

        gamepad.leftThumbstick.valueChangedHandler = { [weak self] _, xValue, yValue in
            guard abs(xValue) > 0.65 || abs(yValue) > 0.65 else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let now = Date()
                guard now.timeIntervalSince(self.lastStickFire) >= self.stickDebounceInterval else { return }
                self.lastStickFire = now
                if abs(xValue) >= abs(yValue) {
                    self.emit(xValue < 0 ? .moveLeft : .moveRight)
                } else {
                    self.emit(yValue > 0 ? .moveUp : .moveDown)
                }
            }
        }

        gamepad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.confirm) }
        }
        gamepad.buttonB.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.back) }
        }
        gamepad.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.gameSettings) }
        }
        gamepad.buttonY.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.launchSteamBigPicture) }
        }
        gamepad.rightShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed else { return }
            Task { @MainActor [weak self] in self?.emit(.toggleDebugHUD) }
        }
    }

    private func emit(_ action: GamepadAction) {
        onAction?(action)
    }
}
