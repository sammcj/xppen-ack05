import SwiftUI
import ACK05Core

struct MenuBarView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Group {
            statusSection
            Divider()
            profileSection
            Divider()
            utilitySection
        }
    }

    @ViewBuilder
    private var statusSection: some View {
        if !state.daemonLive {
            Text("Daemon not running")
        } else if state.connected {
            Text("Remote connected")
        } else {
            Text("Remote disconnected")
        }
        if let bundle = state.status?.frontmostBundleID {
            Text("Frontmost: \(bundle)")
                .font(.caption)
        }
    }

    @ViewBuilder
    private var profileSection: some View {
        if let profiles = state.status?.profiles, !profiles.isEmpty {
            ForEach(profiles, id: \.id) { profile in
                Button {
                    state.setActiveProfile(profile.id)
                } label: {
                    HStack {
                        Image(systemName: isActive(profile.id) ? "checkmark" : "")
                            .frame(width: 12)
                        Text(profile.name)
                    }
                }
            }
        } else {
            Text("No profiles")
        }
    }

    @ViewBuilder
    private var utilitySection: some View {
        Button("Preferences…") { showSettings() }
            .keyboardShortcut(",")
        Button("Reveal config in Finder") {
            let url = ConfigStore.defaultPath
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
        Button("Quit") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func isActive(_ id: String) -> Bool {
        state.status?.activeProfileID == id
    }

    private func showSettings() {
        SettingsWindow.present { openSettings() }
    }
}
