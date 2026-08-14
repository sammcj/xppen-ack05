import SwiftUI
import ACK05Core

/// Rows the Mapping tab's button list displays, in physical layout order.
private let buttonRows: [ACK05Core.Button] = [
    .b1, .b2, .b3,
    .b4, .b5, .b6,
    .b7,
    .b8, .b9, .b10,
    .dialCW, .dialCCW, .dialClick,
]

struct MappingTab: View {
    @EnvironmentObject var state: AppState
    @State private var selectedProfileID: String?
    @State private var selectedButton: ACK05Core.Button = .b1

    var body: some View {
        if state.config == nil {
            ProgressView("Loading config…")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                RemoteLayoutView(selected: $selectedButton)
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .underPageBackgroundColor)))

                Divider()

                HStack(alignment: .top, spacing: 0) {
                    leftPanel
                        .frame(width: 300)
                    Divider()
                        .padding(.horizontal, 14)
                    rightPanel
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding()
            .onAppear { ensureSelection() }
        }
    }

    // MARK: left — profile list + button list

    @ViewBuilder
    private var leftPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            profileSelector
            Divider()
            Text("Buttons").font(.headline)
            List(selection: Binding(
                get: { selectedButton },
                set: { selectedButton = $0 ?? .b1 }
            )) {
                ForEach(buttonRows, id: \.self) { btn in
                    HStack {
                        Text(label(for: btn)).frame(width: 80, alignment: .leading)
                        Text(describeBinding(btn))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .tag(btn)
                }
            }
            .listStyle(.inset)
        }
    }

    @ViewBuilder
    private var profileSelector: some View {
        HStack {
            Text("Profile").font(.headline)
            Spacer()
            Menu(menuTitle) {
                ForEach(state.config?.profiles ?? [], id: \.id) { profile in
                    Button {
                        selectedProfileID = profile.id
                    } label: {
                        if profile.id == state.config?.activeProfileId {
                            Text("\(profile.name) ✓ active")
                        } else {
                            Text(profile.name)
                        }
                    }
                }
            }
            .frame(maxWidth: 220)
        }
        HStack {
            Button("+ New") { addProfile() }
            Button("Duplicate") { duplicateProfile() }
                .disabled(selectedProfileID == nil)
            Button("Delete") { deleteProfile() }
                .disabled((state.config?.profiles.count ?? 0) <= 1)
            Spacer()
            Button("Make Active") { makeActive() }
                .disabled(!canMakeActive)
        }
        .buttonStyle(.borderless)
        .font(.caption)
        if !isSelectedActive {
            Text("⚠︎ You're editing a non-active profile. Presses still fire the active one until you choose Make Active.")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }

    private var menuTitle: String {
        guard let profile = currentProfile() else { return "—" }
        if profile.id == state.config?.activeProfileId {
            return "\(profile.name) (active)"
        }
        return profile.name
    }

    private var isSelectedActive: Bool {
        guard let selectedProfileID, let active = state.config?.activeProfileId else { return false }
        return selectedProfileID == active
    }

    private var canMakeActive: Bool {
        guard let selectedProfileID else { return false }
        return selectedProfileID != state.config?.activeProfileId
    }

    private func makeActive() {
        guard let id = selectedProfileID else { return }
        state.setActiveProfile(id)
    }

    // MARK: right — binding editor

    @ViewBuilder
    private var rightPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Binding for \(label(for: selectedButton))")
                .font(.headline)
            BindingEditor(
                action: binding(for: selectedButton),
                onSave: { newAction in setBinding(newAction) },
                onClear: { setBinding(nil) }
            )
            Spacer()
        }
    }

    // MARK: - helpers

    private func label(for btn: ACK05Core.Button) -> String {
        switch btn {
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
        case .dialClick: return "Dial Click"
        }
    }

    private func describeBinding(_ btn: ACK05Core.Button) -> String {
        guard let profile = currentProfile(),
              let action = profile.bindings[btn] ?? nil else { return "—" }
        return BindingEditor.describe(action)
    }

    private func currentProfile() -> Profile? {
        guard let cfg = state.config else { return nil }
        return cfg.profiles.first(where: { $0.id == selectedProfileID })
    }

    private func binding(for btn: ACK05Core.Button) -> Action? {
        currentProfile()?.bindings[btn] ?? nil
    }

    private func ensureSelection() {
        if selectedProfileID == nil {
            selectedProfileID = state.config?.activeProfileId ?? state.config?.profiles.first?.id
        }
    }

    // MARK: - mutations

    private func setBinding(_ action: Action?) {
        guard var cfg = state.config,
              let id = selectedProfileID,
              let idx = cfg.profiles.firstIndex(where: { $0.id == id }) else { return }
        cfg.profiles[idx].bindings[selectedButton] = action
        state.save(cfg)
    }

    private func addProfile() {
        guard var cfg = state.config else { return }
        let id = "profile-\(Int(Date().timeIntervalSince1970))"
        let profile = Profile(id: id, name: "New Profile", bindings: [:])
        cfg.profiles.append(profile)
        state.save(cfg)
        selectedProfileID = id
    }

    private func duplicateProfile() {
        guard var cfg = state.config, let src = currentProfile() else { return }
        let id = "\(src.id)-copy-\(Int(Date().timeIntervalSince1970))"
        let copy = Profile(id: id, name: "\(src.name) Copy", bindings: src.bindings)
        cfg.profiles.append(copy)
        state.save(cfg)
        selectedProfileID = id
    }

    private func deleteProfile() {
        guard var cfg = state.config,
              let id = selectedProfileID,
              cfg.profiles.count > 1 else { return }
        cfg.profiles.removeAll { $0.id == id }
        if cfg.activeProfileId == id {
            cfg.activeProfileId = cfg.profiles.first?.id ?? ""
        }
        state.save(cfg)
        selectedProfileID = cfg.profiles.first?.id
    }
}
