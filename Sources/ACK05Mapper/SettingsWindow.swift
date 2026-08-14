import SwiftUI
import AppKit

/// Opening the Settings scene from a menu-bar app has two problems, and they
/// look like one bug:
///
/// - `.accessory` apps are not brought forward when a window opens, so it
///   appears behind whatever was already on screen.
/// - The scene's window is an `NSPanel`, which defaults to
///   `hidesOnDeactivate` in an accessory app, so it drops behind everything
///   again the moment you click away.
///
/// Becoming a regular app for as long as the window is open fixes both. The
/// Dock icon appears while Preferences is open and goes away when it closes.
@MainActor
enum SettingsWindow {
    private static var closeObserver: NSObjectProtocol?

    static func present(_ openSettings: () -> Void) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        openSettings()
        // The window does not exist until SwiftUI has processed the open.
        DispatchQueue.main.async { configure() }
    }

    private static func configure() {
        guard let window = NSApp.windows.first(where: isSettingsWindow) else { return }
        window.hidesOnDeactivate = false
        window.collectionBehavior.insert(.fullScreenAuxiliary)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        NSApp.activate()
        observeClose(of: window)
    }

    private static func observeClose(of window: NSWindow) {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                _ = NSApp.setActivationPolicy(.accessory)
            }
        }
    }

    private static func isSettingsWindow(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.hasPrefix("com_apple_SwiftUI_Settings") == true
    }
}
