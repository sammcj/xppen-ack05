import Foundation

/// Parses 8-byte HID keyboard reports (Report ID 0x06) from the ACK05 over BLE
/// into `ButtonEvent`s. Report layout: `[reportID, modifier, sc1, sc2, sc3, sc4, sc5, sc6]`.
///
/// The parser is stateful: it remembers which `Button`s were "pressed" in the previous
/// report so it can emit edge-triggered `.pressed` / `.released` events. Dial CW/CCW
/// are emitted as `.pulse` on the press edge and have no release event.
public struct KeyboardReportParser {
    public static let reportID: UInt8 = 0x06
    public static let frameLength = 8

    /// Default (modifier, scancode) → Button map for the ACK05 in BLE keyboard mode.
    /// Derived from XP-Pen's factory default keymap, confirmed empirically via
    /// `scripts/probe-input-paths.swift`. `K11` (dial click) is not yet in this table —
    /// append once observed on hardware.
    private static let defaultMap: [(mod: UInt8, sc: UInt8, button: Button)] = [
        (0x01, 0x12, .b1),       // Ctrl+O
        (0x01, 0x11, .b2),       // Ctrl+N
        (0x00, 0x3E, .b3),       // F5
        (0x02, 0x00, .b4),       // Shift only
        (0x01, 0x00, .b5),       // Ctrl only
        (0x04, 0x00, .b6),       // Alt only
        (0x01, 0x16, .b7),       // Ctrl+S
        (0x01, 0x1D, .b8),       // Ctrl+Z
        (0x00, 0x2C, .b9),       // Space
        (0x03, 0x1D, .b10),      // Ctrl+Shift+Z
        (0x01, 0x57, .dialCW),   // Ctrl+Keypad+
        (0x01, 0x56, .dialCCW),  // Ctrl+Keypad-
    ]

    private static let pulseButtons: Set<Button> = [.dialCW, .dialCCW]

    private var currentlyPressed: Set<Button> = []

    public init() {}

    public mutating func parse(reportID: UInt8, bytes: [UInt8]) -> [ButtonEvent] {
        guard reportID == Self.reportID else { return [] }
        guard bytes.count >= Self.frameLength else { return [] }

        let modifier = bytes[1]
        let scancodes = Array(bytes[2..<Self.frameLength]).filter { $0 != 0 }

        var current: Set<Button> = []
        if scancodes.isEmpty {
            // Modifier-only case (K4/K5/K6) — mod != 0, all scancodes zero.
            if modifier != 0, let button = Self.lookup(mod: modifier, sc: 0) {
                current.insert(button)
            }
        } else {
            for sc in scancodes {
                if let button = Self.lookup(mod: modifier, sc: sc) {
                    current.insert(button)
                }
            }
        }

        let now = Date()
        var events: [ButtonEvent] = []

        for button in current.subtracting(currentlyPressed) {
            let kind: ButtonEventKind = Self.pulseButtons.contains(button) ? .pulse : .pressed
            events.append(ButtonEvent(button: button, kind: kind, timestamp: now))
        }
        for button in currentlyPressed.subtracting(current) {
            // Pulse buttons emit nothing on release — their .pulse already fired.
            if !Self.pulseButtons.contains(button) {
                events.append(ButtonEvent(button: button, kind: .released, timestamp: now))
            }
        }

        // Pulse buttons are never "held" — drop them from the tracked set immediately.
        currentlyPressed = current.subtracting(Self.pulseButtons)
        return events
    }

    private static func lookup(mod: UInt8, sc: UInt8) -> Button? {
        defaultMap.first(where: { $0.mod == mod && $0.sc == sc })?.button
    }
}
