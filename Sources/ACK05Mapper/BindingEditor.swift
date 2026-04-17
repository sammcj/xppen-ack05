import SwiftUI
import ACK05Core
import AppKit

/// Edits one `Action?`. The user picks an action type and fills in its payload;
/// "Save" writes the result through the provided callback, "Clear" writes nil.
struct BindingEditor: View {
    let action: Action?
    let onSave: (Action) -> Void
    let onClear: () -> Void

    @State private var kind: Kind = .unbound
    @State private var keys: String = ""
    @State private var shellCommand: String = ""
    @State private var bundleId: String = ""
    @State private var appleScript: String = ""
    @State private var text: String = ""
    @State private var systemAction: SystemActionKind = .missionControl
    @State private var scrollDir: ScrollDirection = .up
    @State private var scrollAmount: Int = 3
    @State private var smoothScrollPixels: Int = 80
    @State private var isRecording = false

    enum Kind: String, CaseIterable, Identifiable {
        case unbound, keystroke, shell, appLaunch, applescript, text, system, scroll, smoothScroll
        var id: String { rawValue }
        var label: String {
            switch self {
            case .unbound:      return "Unbound"
            case .keystroke:    return "Keystroke"
            case .shell:        return "Shell command"
            case .appLaunch:    return "Launch app"
            case .applescript:  return "AppleScript"
            case .text:         return "Type text"
            case .system:       return "System action"
            case .scroll:       return "Scroll (stepped)"
            case .smoothScroll: return "Scroll (smooth, trackpad-style)"
            }
        }
    }

    var body: some View {
        Form {
            Picker("Action", selection: $kind) {
                ForEach(Kind.allCases) { k in
                    Text(k.label).tag(k)
                }
            }

            switch kind {
            case .unbound:
                Text("This button will not trigger any action.")
                    .foregroundStyle(.secondary)
            case .keystroke:
                KeystrokeRecorder(text: $keys) { _ in }
                Text("Click the box then press any combo. ESC cancels. Good 'safe' combos on macOS: ⌃⌥⇧⌘+A..Z — nothing binds those by default.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .shell:
                TextField("/bin/sh -c …", text: $shellCommand)
                Text("Runs via /bin/sh -c. Stderr logged via os_log.")
                    .font(.caption).foregroundStyle(.secondary)
            case .appLaunch:
                HStack {
                    TextField("com.apple.Safari", text: $bundleId)
                    Button("Pick App…") { pickApp() }
                }
            case .applescript:
                TextEditor(text: $appleScript)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 80)
            case .text:
                TextField("Typed text", text: $text)
            case .system:
                Picker("System action", selection: $systemAction) {
                    ForEach(SystemActionKind.allCases, id: \.self) { s in
                        Text(label(for: s)).tag(s)
                    }
                }
            case .scroll:
                Picker("Direction", selection: $scrollDir) {
                    Text("Up").tag(ScrollDirection.up)
                    Text("Down").tag(ScrollDirection.down)
                    Text("Left").tag(ScrollDirection.left)
                    Text("Right").tag(ScrollDirection.right)
                }
                Stepper("Lines: \(scrollAmount)", value: $scrollAmount, in: 1...20)
            case .smoothScroll:
                Picker("Direction", selection: $scrollDir) {
                    Text("Up").tag(ScrollDirection.up)
                    Text("Down").tag(ScrollDirection.down)
                    Text("Left").tag(ScrollDirection.left)
                    Text("Right").tag(ScrollDirection.right)
                }
                Stepper("Pixels per tick: \(smoothScrollPixels)", value: $smoothScrollPixels, in: 10...400, step: 10)
                Text("Animates ~180ms per dial tick with ease-out. Rapid ticks stack for a trackpad-like flick feel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Clear") { onClear() }
                    .disabled(action == nil)
                Spacer()
                Button("Save") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!isValid)
            }
        }
        .onAppear(perform: populateFromAction)
        .onChange(of: action) { _, _ in populateFromAction() }
    }

    private var isValid: Bool {
        switch kind {
        case .unbound:      return false
        case .keystroke:    return !keys.trimmingCharacters(in: .whitespaces).isEmpty
        case .shell:        return !shellCommand.trimmingCharacters(in: .whitespaces).isEmpty
        case .appLaunch:    return !bundleId.trimmingCharacters(in: .whitespaces).isEmpty
        case .applescript:  return !appleScript.trimmingCharacters(in: .whitespaces).isEmpty
        case .text:         return !text.isEmpty
        case .system:       return true
        case .scroll:       return scrollAmount > 0
        case .smoothScroll: return smoothScrollPixels > 0
        }
    }

    private func save() {
        let action: Action
        switch kind {
        case .unbound:     return
        case .keystroke:
            let parts = keys.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            action = .keystroke(keys: parts)
        case .shell:        action = .shell(command: shellCommand)
        case .appLaunch:    action = .appLaunch(bundleId: bundleId)
        case .applescript:  action = .applescript(source: appleScript)
        case .text:         action = .text(string: text)
        case .system:       action = .system(systemAction)
        case .scroll:       action = .scroll(direction: scrollDir, amount: scrollAmount)
        case .smoothScroll: action = .smoothScroll(direction: scrollDir, pixels: smoothScrollPixels)
        }
        onSave(action)
    }

    private func populateFromAction() {
        guard let action else { kind = .unbound; return }
        switch action {
        case .keystroke(let k):
            kind = .keystroke; keys = k.joined(separator: " ")
        case .shell(let cmd):
            kind = .shell; shellCommand = cmd
        case .appLaunch(let id):
            kind = .appLaunch; bundleId = id
        case .applescript(let src):
            kind = .applescript; appleScript = src
        case .text(let s):
            kind = .text; text = s
        case .system(let sa):
            kind = .system; systemAction = sa
        case .scroll(let dir, let amt):
            kind = .scroll; scrollDir = dir; scrollAmount = amt
        case .smoothScroll(let dir, let px):
            kind = .smoothScroll; scrollDir = dir; smoothScrollPixels = px
        }
    }

    // MARK: - app picker

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url,
           let bundle = Bundle(url: url),
           let id = bundle.bundleIdentifier {
            bundleId = id
        }
    }

    // MARK: - description helpers

    static func describe(_ action: Action) -> String {
        switch action {
        case .keystroke(let k):     return "⌨ " + KeystrokeRecorder.prettify(k.joined(separator: " "))
        case .shell(let c):         return "$ " + c
        case .appLaunch(let id):    return "▶ " + id
        case .applescript:          return "AppleScript…"
        case .text(let s):          return "⟩ " + s
        case .system(let s):        return "⚙ " + String(describing: s)
        case .scroll(let d, let a): return "⇅ \(d) × \(a)"
        case .smoothScroll(let d, let p): return "〰 \(d) × \(p)px"
        }
    }

    private func label(for kind: SystemActionKind) -> String {
        switch kind {
        case .missionControl:  return "Mission Control"
        case .showDesktop:     return "Show Desktop"
        case .launchpad:       return "Launchpad"
        case .volumeUp:        return "Volume Up"
        case .volumeDown:      return "Volume Down"
        case .mute:            return "Mute"
        case .brightnessUp:    return "Brightness Up"
        case .brightnessDown:  return "Brightness Down"
        case .playPause:       return "Play / Pause"
        case .nextTrack:       return "Next Track"
        case .previousTrack:   return "Previous Track"
        }
    }

}

extension SystemActionKind: CaseIterable {
    public static var allCases: [SystemActionKind] {
        [.missionControl, .showDesktop, .launchpad,
         .volumeUp, .volumeDown, .mute,
         .brightnessUp, .brightnessDown,
         .playPause, .nextTrack, .previousTrack]
    }
}
