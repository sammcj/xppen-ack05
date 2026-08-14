import Foundation
import CoreGraphics

public struct TextAction: ActionExecutor {
    public let string: String
    public init(string: String) { self.string = string }

    public func execute() throws {
        // .privateState so typed text doesn't inherit system modifiers
        // (the ACK05's own Ctrl/Shift/Alt held down during the action would
        // otherwise get applied to each injected character).
        let source = CGEventSource(stateID: .privateState)
        for scalar in string.unicodeScalars {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up   = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else { continue }
            down.flags = []
            up.flags = []
            var utf16 = Array(String(scalar).utf16)
            down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            InjectedEventMarker.stamp(down)
            InjectedEventMarker.stamp(up)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }
}
