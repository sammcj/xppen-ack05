import SwiftUI
import ACK05Core

/// Visual map of the ACK05. Shows every physical button (K1..K10, dial CW/CCW,
/// K11 dial click) in its real physical arrangement. Users click a button to
/// select it for editing, and the button that was just physically pressed
/// pulses briefly so you can identify "which one is K5" by pressing it.
struct RemoteLayoutView: View {
    @EnvironmentObject var state: AppState
    @Binding var selected: ACK05Core.Button

    private let unit: CGFloat = 54
    private let gap: CGFloat = 6

    /// K7 spans rows 1-2, K9 spans two columns, so the block is 4 units wide by 3 tall.
    private var blockWidth: CGFloat { unit * 4 + gap * 3 }
    private var blockHeight: CGFloat { unit * 3 + gap * 2 }

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            dial
            keyGrid
        }
        .padding(.vertical, 10)
    }

    // MARK: - dial

    private var dial: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.35), lineWidth: 10)

            rotationZone(.dialCCW, glyph: "↺", edge: .leading)
            rotationZone(.dialCW, glyph: "↻", edge: .trailing)

            keyCell(.dialClick, "K11", sub: "dial click")
                .frame(width: unit + 14, height: unit + 14)
        }
        .frame(width: blockHeight, height: blockHeight)
    }

    /// Half of the ring: a tappable arc-ish region with its direction glyph.
    private func rotationZone(_ button: ACK05Core.Button,
                              glyph: String,
                              edge: HorizontalAlignment) -> some View {
        let active = isActive(button)
        return HStack {
            if edge == .trailing { Spacer() }
            Text(glyph)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(active ? Color.accentColor : Color.secondary)
                .frame(width: 44, height: blockHeight)
                .contentShape(Rectangle())
                .onTapGesture { selected = button }
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.accentColor, lineWidth: selected == button ? 2 : 0)
                        .padding(.vertical, 44)
                )
            if edge == .leading { Spacer() }
        }
        .frame(width: blockHeight, height: blockHeight)
    }

    // MARK: - key grid

    private var keyGrid: some View {
        VStack(spacing: gap) {
            HStack(alignment: .top, spacing: gap) {
                VStack(spacing: gap) {
                    HStack(spacing: gap) {
                        key(.b1, "K1")
                        key(.b2, "K2")
                        key(.b3, "K3")
                    }
                    HStack(spacing: gap) {
                        key(.b4, "K4")
                        key(.b5, "K5")
                        key(.b6, "K6")
                    }
                }
                key(.b7, "K7", height: unit * 2 + gap)
            }
            HStack(spacing: gap) {
                key(.b8, "K8")
                key(.b9, "K9", width: unit * 2 + gap)
                key(.b10, "K10")
            }
        }
        .frame(width: blockWidth, height: blockHeight)
    }

    // MARK: - helpers

    private func key(_ button: ACK05Core.Button,
                     _ label: String,
                     width: CGFloat? = nil,
                     height: CGFloat? = nil) -> some View {
        keyCell(button, label, sub: nil)
            .frame(width: width ?? unit, height: height ?? unit)
    }

    private func keyCell(_ button: ACK05Core.Button,
                         _ label: String,
                         sub: String?) -> some View {
        KeyCell(label: label,
                sub: sub,
                isSelected: selected == button,
                isPressed: isActive(button))
            .onTapGesture { selected = button }
    }

    private func isActive(_ b: ACK05Core.Button) -> Bool {
        state.recentlyPressed == b
    }
}

private struct KeyCell: View {
    let label: String
    let sub: String?
    let isSelected: Bool
    let isPressed: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(borderColor, lineWidth: isSelected ? 2 : 1)
                )
            VStack(spacing: 1) {
                Text(label)
                    .font(.system(.callout, design: .rounded))
                    .fontWeight(.medium)
                if let sub {
                    Text(sub)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 7))
        .animation(.easeOut(duration: 0.15), value: isPressed)
    }

    private var fillColor: Color {
        if isPressed { return Color.accentColor.opacity(0.7) }
        if isSelected { return Color.accentColor.opacity(0.12) }
        return Color(nsColor: .controlBackgroundColor)
    }

    private var borderColor: Color {
        if isPressed || isSelected { return Color.accentColor }
        return Color.secondary.opacity(0.3)
    }
}
