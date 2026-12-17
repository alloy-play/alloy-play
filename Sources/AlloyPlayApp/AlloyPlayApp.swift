import AppKit
import SwiftUI
import AlloyPlayUI

final class AlloyPlayAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct AlloyPlayDesktopApp: App {
    @NSApplicationDelegateAdaptor(AlloyPlayAppDelegate.self) private var appDelegate
    @StateObject private var model = AlloyPlayAppModel()

    var body: some Scene {
        WindowGroup("AlloyPlay") {
            GamingModeRootView(model: model)
                .frame(minWidth: 1080, minHeight: 680)
        }
        .commands {
            CommandMenu("Debug") {
                Toggle("Debug Mode (Floating Telemetry HUD + Metal FPS)", isOn: Binding(
                    get: { model.settings.debugMode },
                    set: { model.setDebugMode($0) }
                ))
                .keyboardShortcut("d", modifiers: [.command, .shift])

                Button("Move Debug HUD Corner") {
                    model.cycleHUDCorner()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Divider()

                Button("Force Kill Active Wine Game") {
                    model.forceKillActiveGames()
                }
            }
        }
    }
}
