import SwiftUI
import ACK05Core

@main
struct ACK05MapperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView().environmentObject(model)
        } label: {
            Label {
                Text(menuLabel)
            } icon: {
                Image(systemName: model.connected ? "dial.medium.fill" : "dial.medium")
            }
        }
        .menuBarExtraStyle(.menu)

        Settings {
            PreferencesView().environmentObject(model)
        }
    }

    private var menuLabel: String {
        if let status = model.status {
            return status.activeProfileName
        }
        return "ACK05"
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
