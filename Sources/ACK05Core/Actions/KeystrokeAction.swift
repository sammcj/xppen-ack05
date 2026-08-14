import Foundation
import CoreGraphics

public struct KeystrokeAction: ActionExecutor {
    public let keys: [String]
    public init(keys: [String]) { self.keys = keys }

    public enum Error: Swift.Error, Equatable {
        case unknownKey(String)
        case noPrimaryKey
    }

    public func execute() throws {
        let parts = KeyCodeMap.partition(keys)
        guard let primary = parts.keys.first else {
            throw Error.noPrimaryKey
        }
        let flags = parts.modifiers.reduce(CGEventFlags()) { $0.union($1) }

        // Use .privateState so our injected events carry ONLY the flags we
        // explicitly set. .hidSystemState inherits the live system modifier
        // state, which at this moment still sees the ACK05's underlying
        // modifier (e.g. Ctrl for Ctrl+O on K1) as held - our "a" event would
        // otherwise deliver as Ctrl+a, not a plain 'a'.
        let source = CGEventSource(stateID: .privateState)

        let down = CGEvent(keyboardEventSource: source, virtualKey: primary, keyDown: true)
        down?.flags = flags
        down.map(InjectedEventMarker.stamp)
        down?.post(tap: .cghidEventTap)

        let up = CGEvent(keyboardEventSource: source, virtualKey: primary, keyDown: false)
        up?.flags = flags
        up.map(InjectedEventMarker.stamp)
        up?.post(tap: .cghidEventTap)
    }
}
