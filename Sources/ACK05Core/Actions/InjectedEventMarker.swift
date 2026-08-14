import Foundation
import CoreGraphics

/// Marks events we synthesise so `KeystrokeSuppressor` does not eat them.
///
/// Only matters on the keyboard (Bluetooth) path: `markPending` queues a
/// `(flags, keyCode)` for 50 ms, and an action posting that same combination
/// inside the window would otherwise match its own pending entry. Binding K7
/// (firmware `Ctrl+S`) to a keystroke involving `Ctrl+S` is the obvious case.
public enum InjectedEventMarker {
    public static let value: Int64 = 0xAC05

    public static func stamp(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: value)
    }

    public static func isOurs(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUserData) == value
    }
}
