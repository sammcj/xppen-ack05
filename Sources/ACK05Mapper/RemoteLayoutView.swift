import SwiftUI
import ACK05Core

/// Visual map of the ACK05. Shows every physical button (K1..K10, dial CW/CCW,
/// K11 dial click) in its real physical arrangement. Users click a button to
/// select it for editing, and the button that was just physically pressed
/// pulses briefly so you can identify "which one is K5" by pressing it.
struct RemoteLayoutView: View {
    @EnvironmentObject var state: AppState
    @Binding var selected: ACK05Core.Button

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            dial
            keyGrid
        }
        .padding(.vertical, 8)
    }

    // MARK: - dial

    private var dial: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.5), lineWidth: 2)
                .frame(width: 140, height: 140)

            // Rotation hints
            Text("↺").font(.title).offset(x: -50)
                .foregroundStyle(isActive(.dialCCW) ? Color.accentColor : .secondary)
            Text("↻").font(.title).offset(x: 50)
                .foregroundStyle(isActive(.dialCW) ? Color.accentColor : .secondary)

            // Tap zones for CW / CCW (invisible, for click-to-select)
            HStack(spacing: 0) {
                Rectangle().fill(Color.clear).frame(width: 60, height: 140)
                    .contentShape(Rectangle())
                    .onTapGesture { selected = .dialCCW }
                Rectangle().fill(Color.clear).frame(width: 20, height: 140)
                Rectangle().fill(Color.clear).frame(width: 60, height: 140)
                    .contentShape(Rectangle())
                    .onTapGesture { selected = .dialCW }
            }
            .frame(width: 140, height: 140)

            // K11 center
            KeyCell(label: "K11",
                    sub: "dial click",
                    disabled: true,
                    isSelected: selected == .dialClick,
                    isPressed: isActive(.dialClick))
                .frame(width: 64, height: 64)
                .onTapGesture { selected = .dialClick }
        }
        .frame(width: 160)
    }

    // MARK: - key grid

    private var keyGrid: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    key(.b1, "K1")
                    key(.b2, "K2")
                    key(.b3, "K3")
                }
                HStack(spacing: 6) {
                    key(.b4, "K4")
                    key(.b5, "K5")
                    key(.b6, "K6")
                }
                HStack(spacing: 6) {
                    key(.b8, "K8")
                    keyWide(.b9, "K9")
                    key(.b10, "K10")
                }
            }
            keyTall(.b7, "K7")
        }
    }

    // MARK: - helpers

    private func key(_ button: ACK05Core.Button, _ label: String) -> some View {
        KeyCell(label: label,
                sub: nil,
                disabled: false,
                isSelected: selected == button,
                isPressed: isActive(button))
            .frame(width: 56, height: 56)
            .onTapGesture { selected = button }
    }

    private func keyWide(_ button: ACK05Core.Button, _ label: String) -> some View {
        KeyCell(label: label,
                sub: nil,
                disabled: false,
                isSelected: selected == button,
                isPressed: isActive(button))
            .frame(width: 118, height: 56)
            .onTapGesture { selected = button }
    }

    private func keyTall(_ button: ACK05Core.Button, _ label: String) -> some View {
        KeyCell(label: label,
                sub: nil,
                disabled: false,
                isSelected: selected == button,
                isPressed: isActive(button))
            .frame(width: 56, height: 118)
            .onTapGesture { selected = button }
    }

    private func isActive(_ b: ACK05Core.Button) -> Bool {
        state.recentlyPressed == b
    }
}

private struct KeyCell: View {
    let label: String
    let sub: String?
    let disabled: Bool
    let isSelected: Bool
    let isPressed: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(borderColor, lineWidth: isSelected ? 2 : 1)
                )
            VStack(spacing: 2) {
                Text(label)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.medium)
                if let sub {
                    Text(sub).font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(disabled ? Color.secondary : .primary)
        }
        .animation(.easeOut(duration: 0.15), value: isPressed)
        .help(disabled ? "K11 dial-click is not detectable over BLE — shown for reference only" : "")
    }

    private var fillColor: Color {
        if isPressed { return Color.accentColor.opacity(0.7) }
        if isSelected { return Color.accentColor.opacity(0.12) }
        return Color(nsColor: .controlBackgroundColor)
    }

    private var borderColor: Color {
        if isPressed { return Color.accentColor }
        if isSelected { return Color.accentColor }
        return Color.secondary.opacity(0.3)
    }
}
