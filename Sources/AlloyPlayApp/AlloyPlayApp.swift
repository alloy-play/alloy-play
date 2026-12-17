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

    var body: some Scene {
        WindowGroup("AlloyPlay") {
            GamingModeRootView()
                .frame(minWidth: 960, minHeight: 600)
        }
    }
}
