import SwiftUI
import ACK05Core

struct AdvancedTab: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            Section("Status") {
                LabeledContent("Daemon") {
                    Text(state.daemonLive ? "Running" : "Not running")
                        .foregroundStyle(state.daemonLive ? .green : .red)
                }
                LabeledContent("Remote") {
                    Text(state.connected ? "Connected" : "Disconnected")
                        .foregroundStyle(state.connected ? .green : .secondary)
                }
                if let path = state.status?.inputPath, path != .none {
                    LabeledContent("Connection") {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(path.displayName)
                            if !path.supportsDialClick {
                                Text("Connect over USB for the dial click")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                permissionRow("Input Monitoring",
                              access: state.status?.inputMonitoring,
                              settings: Permissions.inputMonitoringSettingsURL)
                permissionRow("Accessibility",
                              access: state.status?.accessibility,
                              settings: Permissions.accessibilitySettingsURL)
                if let bundle = state.status?.frontmostBundleID {
                    LabeledContent("Frontmost", value: bundle)
                }
                if let err = state.status?.lastError {
                    LabeledContent("Last error", value: err)
                }
            }

            Section("Profile switching") {
                Picker("Cycle button", selection: cycleBinding) {
                    Text("None").tag(nil as ACK05Core.Button?)
                    Divider()
                    ForEach(ACK05Core.Button.allCases, id: \.self) { b in
                        Text(Self.label(b)).tag(b as ACK05Core.Button?)
                    }
                }
                Text("Pressing this button cycles through profiles. K11 only reports over USB or the 2.4GHz dongle, not Bluetooth.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section("Danger zone") {
                Button("Reveal config in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([ConfigStore.defaultPath])
                }
                Button("Reset to defaults…") {
                    resetToDefaults()
                }
                .foregroundStyle(.red)
            }
        }
        .padding()
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func permissionRow(_ title: String,
                               access: Permissions.Access?,
                               settings: URL) -> some View {
        if let access {
            LabeledContent(title) {
                Text(access.isGranted ? "Granted" : "Not granted")
                    .foregroundStyle(access.isGranted ? .green : .red)
            }
            if !access.isGranted {
                Button("Open \(title) settings…") {
                    NSWorkspace.shared.open(settings)
                }
            }
        }
    }

    private var cycleBinding: Binding<ACK05Core.Button?> {
        Binding(
            get: { state.config?.profileCycleButton },
            set: { new in
                guard var cfg = state.config else { return }
                cfg.profileCycleButton = new
                state.save(cfg)
            }
        )
    }

    private func resetToDefaults() {
        state.save(DefaultConfig.make())
    }

    private static func label(_ b: ACK05Core.Button) -> String {
        switch b {
        case .b1: return "K1"
        case .b2: return "K2"
        case .b3: return "K3"
        case .b4: return "K4"
        case .b5: return "K5"
        case .b6: return "K6"
        case .b7: return "K7"
        case .b8: return "K8"
        case .b9: return "K9"
        case .b10: return "K10"
        case .dialCW: return "Dial CW"
        case .dialCCW: return "Dial CCW"
        case .dialClick: return "Dial Click (K11)"
        }
    }
}
