import SwiftUI
import AppKit

/// A compact keystroke-capture field. Click to arm; modifiers held appear live
/// as ⇧⌃⌥⌘ icons; pressing a real key finalises the combo and calls `onRecord`.
/// ESC cancels, Delete clears.
struct KeystrokeRecorder: View {
    /// Current value as a space-separated string ("cmd shift z") — shown when
    /// idle, replaced live while recording.
    @Binding var text: String
    var onRecord: (String) -> Void

    @State private var isRecording = false
    @State private var liveModifiers: NSEvent.ModifierFlags = []
    @State private var liveChar: String?
    @State private var keyDownMonitor: Any?
    @State private var flagsMonitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                HStack(spacing: 6) {
                    Image(systemName: isRecording ? "record.circle.fill" : "record.circle")
                        .foregroundStyle(isRecording ? Color.red : .secondary)
                    Text(displayText.isEmpty ? "Click to record…" : displayText)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(isRecording ? Color.accentColor : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isRecording ? Color.accentColor : Color.secondary.opacity(0.4),
                                lineWidth: isRecording ? 2 : 1)
                )
            }
            .buttonStyle(.plain)

            if !text.isEmpty && !isRecording {
                Button {
                    text = ""
                    onRecord("")
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .help("Clear")
            }
        }
        .onDisappear(perform: stopRecording)
    }

    private var displayText: String {
        if isRecording {
            var parts: [String] = []
            if liveModifiers.contains(.control) { parts.append("⌃") }
            if liveModifiers.contains(.option)  { parts.append("⌥") }
            if liveModifiers.contains(.shift)   { parts.append("⇧") }
            if liveModifiers.contains(.command) { parts.append("⌘") }
            if let c = liveChar { parts.append(c) }
            if parts.isEmpty { return "Press keys…" }
            return parts.joined(separator: " ")
        }
        return Self.prettify(text)
    }

    // MARK: - state transitions

    private func toggle() {
        if isRecording { stopRecording() } else { startRecording() }
    }

    private func startRecording() {
        isRecording = true
        liveModifiers = []
        liveChar = nil

        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { event in
            liveModifiers = event.modifierFlags
            return nil
        }
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            // ESC cancels
            if event.keyCode == 0x35 { stopRecording(); return nil }
            // Synthesize the combo
            let combo = Self.describe(event: event, flags: event.modifierFlags.isEmpty ? liveModifiers : event.modifierFlags)
            liveChar = combo.last
            let result = combo.joined(separator: " ")
            DispatchQueue.main.async {
                text = result
                onRecord(result)
                stopRecording()
            }
            return nil
        }
    }

    private func stopRecording() {
        if let m = flagsMonitor { NSEvent.removeMonitor(m); flagsMonitor = nil }
        if let m = keyDownMonitor { NSEvent.removeMonitor(m); keyDownMonitor = nil }
        isRecording = false
        liveModifiers = []
        liveChar = nil
    }

    // MARK: - describe / prettify

    /// Converts a keyboard event into the "cmd shift z" tokens our KeyCodeMap
    /// understands. Prefers `charactersIgnoringModifiers` for letters/digits so
    /// layout-independent; falls back to named keys from virtual keycode.
    static func describe(event: NSEvent, flags: NSEvent.ModifierFlags) -> [String] {
        var parts: [String] = []
        if flags.contains(.command)   { parts.append("cmd") }
        if flags.contains(.shift)     { parts.append("shift") }
        if flags.contains(.option)    { parts.append("alt") }
        if flags.contains(.control)   { parts.append("ctrl") }
        if flags.contains(.function)  { parts.append("fn") }

        if let name = namedKey(for: event.keyCode) {
            parts.append(name)
        } else if let chars = event.charactersIgnoringModifiers,
                  let first = chars.unicodeScalars.first,
                  first.value >= 0x20 {
            parts.append(String(first).lowercased())
        } else {
            parts.append("key\(event.keyCode)")
        }
        return parts
    }

    /// Renders a stored "cmd shift z" string using Apple glyphs.
    static func prettify(_ text: String) -> String {
        let tokens = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var out: [String] = []
        for t in tokens {
            switch t.lowercased() {
            case "cmd", "command":       out.append("⌘")
            case "shift":                out.append("⇧")
            case "alt", "opt", "option": out.append("⌥")
            case "ctrl", "control":      out.append("⌃")
            case "fn":                   out.append("fn")
            case "return", "enter":      out.append("⏎")
            case "tab":                  out.append("⇥")
            case "space":                out.append("␣")
            case "delete", "backspace":  out.append("⌫")
            case "escape", "esc":        out.append("⎋")
            case "left":                 out.append("←")
            case "right":                out.append("→")
            case "up":                   out.append("↑")
            case "down":                 out.append("↓")
            default: out.append(t.uppercased())
            }
        }
        return out.joined(separator: " ")
    }

    private static func namedKey(for code: UInt16) -> String? {
        switch code {
        case 0x24: return "return"
        case 0x30: return "tab"
        case 0x31: return "space"
        case 0x33: return "delete"
        case 0x35: return "escape"
        case 0x7B: return "left"
        case 0x7C: return "right"
        case 0x7D: return "down"
        case 0x7E: return "up"
        case 0x7A: return "f1"
        case 0x78: return "f2"
        case 0x63: return "f3"
        case 0x76: return "f4"
        case 0x60: return "f5"
        case 0x61: return "f6"
        case 0x62: return "f7"
        case 0x64: return "f8"
        case 0x65: return "f9"
        case 0x6D: return "f10"
        case 0x67: return "f11"
        case 0x6F: return "f12"
        case 0x69: return "f13"
        case 0x6B: return "f14"
        case 0x71: return "f15"
        case 0x6A: return "f16"
        case 0x40: return "f17"
        case 0x4F: return "f18"
        case 0x50: return "f19"
        case 0x5A: return "f20"
        default: return nil
        }
    }
}
