import AppKit
import SwiftUI

@main
struct TunnelglassApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = TunnelStore.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContentView(store: store)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Info.plist sets LSUIElement; this covers `swift run` and Xcode runs without a bundle.
        NSApp.setActivationPolicy(.accessory)
        TunnelStore.shared.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        TunnelStore.shared.stopOwnedTunnels()
    }
}
