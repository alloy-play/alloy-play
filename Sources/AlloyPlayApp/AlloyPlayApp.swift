import SwiftUI
import AlloyPlayUI

@main
struct AlloyPlayDesktopApp: App {
    var body: some Scene {
        WindowGroup("AlloyPlay") {
            GamingModeRootView()
                .frame(minWidth: 960, minHeight: 600)
        }
    }
}
