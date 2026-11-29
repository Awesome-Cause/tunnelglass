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

/// The standard About panel, with the maker credit.
enum AboutPanel {
    // TODO: set to the Awesome Cause website once the URL is confirmed; the credit links to it.
    static let awesomeCauseURL: URL? = nil

    @MainActor static func show() {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: style,
        ]
        let credits = NSMutableAttributedString(string: "Made by Daniel Hayes Smith, ", attributes: attributes)
        var link = attributes
        if let awesomeCauseURL { link[.link] = awesomeCauseURL }
        credits.append(NSAttributedString(string: "Awesome Cause", attributes: link))
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
    }
}
