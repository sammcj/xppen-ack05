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
        let source = CGEventSource(stateID: .hidSystemState)

        let down = CGEvent(keyboardEventSource: source, virtualKey: primary, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)

        let up = CGEvent(keyboardEventSource: source, virtualKey: primary, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
    }
}
