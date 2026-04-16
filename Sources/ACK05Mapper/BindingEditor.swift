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
    @State private var isRecording = false

    enum Kind: String, CaseIterable, Identifiable {
        case unbound, keystroke, shell, appLaunch, applescript, text, system, scroll
        var id: String { rawValue }
        var label: String {
            switch self {
            case .unbound:     return "Unbound"
            case .keystroke:   return "Keystroke"
            case .shell:       return "Shell command"
            case .appLaunch:   return "Launch app"
            case .applescript: return "AppleScript"
            case .text:        return "Type text"
            case .system:      return "System action"
            case .scroll:      return "Scroll"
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
                HStack {
                    TextField("cmd shift z", text: $keys)
                    Button(isRecording ? "Press keys…" : "Record") { beginRecording() }
                        .disabled(isRecording)
                }
                Text("Space-separated names: cmd, shift, alt, ctrl, fn, a-z, 0-9, f1-f20, return, space, esc, etc.")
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
        case .unbound:     return false
        case .keystroke:   return !keys.trimmingCharacters(in: .whitespaces).isEmpty
        case .shell:       return !shellCommand.trimmingCharacters(in: .whitespaces).isEmpty
        case .appLaunch:   return !bundleId.trimmingCharacters(in: .whitespaces).isEmpty
        case .applescript: return !appleScript.trimmingCharacters(in: .whitespaces).isEmpty
        case .text:        return !text.isEmpty
        case .system:      return true
        case .scroll:      return scrollAmount > 0
        }
    }

    private func save() {
        let action: Action
        switch kind {
        case .unbound:     return
        case .keystroke:
            let parts = keys.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            action = .keystroke(keys: parts)
        case .shell:       action = .shell(command: shellCommand)
        case .appLaunch:   action = .appLaunch(bundleId: bundleId)
        case .applescript: action = .applescript(source: appleScript)
        case .text:        action = .text(string: text)
        case .system:      action = .system(systemAction)
        case .scroll:      action = .scroll(direction: scrollDir, amount: scrollAmount)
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
        }
    }

    // MARK: - keystroke recorder

    private func beginRecording() {
        isRecording = true
        var token: Any?
        token = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            defer {
                if let t = token {
                    NSEvent.removeMonitor(t)
                }
                isRecording = false
            }
            let parts = Self.describeEvent(event)
            keys = parts.joined(separator: " ")
            return nil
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
        case .keystroke(let k):     return "⌨ " + k.joined(separator: "+")
        case .shell(let c):         return "$ " + c
        case .appLaunch(let id):    return "▶ " + id
        case .applescript:          return "AppleScript…"
        case .text(let s):          return "⟩ " + s
        case .system(let s):        return "⚙ " + String(describing: s)
        case .scroll(let d, let a): return "⇅ \(d) × \(a)"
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

    private static func describeEvent(_ event: NSEvent) -> [String] {
        var parts: [String] = []
        let f = event.modifierFlags
        if f.contains(.command) { parts.append("cmd") }
        if f.contains(.shift)   { parts.append("shift") }
        if f.contains(.option)  { parts.append("alt") }
        if f.contains(.control) { parts.append("ctrl") }
        if f.contains(.function) { parts.append("fn") }
        // Character representation if printable, else keyCode placeholder.
        if let chars = event.charactersIgnoringModifiers, !chars.isEmpty,
           let first = chars.unicodeScalars.first, first.value >= 0x20 {
            parts.append(String(first))
        } else {
            parts.append("key\(event.keyCode)")
        }
        return parts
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
