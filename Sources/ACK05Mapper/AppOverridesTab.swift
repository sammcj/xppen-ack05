import SwiftUI
import ACK05Core
import AppKit

struct AppOverridesTab: View {
    @EnvironmentObject var state: AppState
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("First match wins.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List(selection: $selection) {
                ForEach(state.config?.appOverrides ?? [], id: \.bundleId) { override in
                    HStack {
                        Text(override.bundleId)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        profilePicker(for: override)
                    }
                    .tag(override.bundleId)
                }
            }
            .listStyle(.inset)
            .frame(minHeight: 200)

            HStack {
                Button("Add app…") { addAppOverride() }
                Button("Remove") { removeSelected() }
                    .disabled(selection == nil)
                Spacer()
            }
        }
        .padding()
    }

    @ViewBuilder
    private func profilePicker(for override: AppOverride) -> some View {
        let profiles = state.config?.profiles ?? []
        Menu(profiles.first(where: { $0.id == override.profileId })?.name ?? "—") {
            ForEach(profiles, id: \.id) { p in
                Button(p.name) { setProfile(p.id, for: override.bundleId) }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func addAppOverride() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK,
              let url = panel.url,
              let bundle = Bundle(url: url),
              let id = bundle.bundleIdentifier,
              var cfg = state.config,
              let firstProfile = cfg.profiles.first
        else { return }

        guard !cfg.appOverrides.contains(where: { $0.bundleId == id }) else { return }
        cfg.appOverrides.append(AppOverride(bundleId: id, profileId: firstProfile.id))
        state.save(cfg)
    }

    private func removeSelected() {
        guard let bundleId = selection,
              var cfg = state.config else { return }
        cfg.appOverrides.removeAll { $0.bundleId == bundleId }
        state.save(cfg)
        selection = nil
    }

    private func setProfile(_ profileId: String, for bundleId: String) {
        guard var cfg = state.config,
              let idx = cfg.appOverrides.firstIndex(where: { $0.bundleId == bundleId }) else { return }
        cfg.appOverrides[idx] = AppOverride(bundleId: bundleId, profileId: profileId)
        state.save(cfg)
    }
}
