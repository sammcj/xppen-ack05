import Foundation

/// Parses the ACK05's vendor-mode bitmask reports (report ID `0x02`, 32 bytes)
/// into `ButtonEvent`s. Unlike `KeyboardReportParser` this sees all 11 buttons
/// including the dial click, and is layout-invariant.
///
/// Layout confirmed on hardware 2026-08-14; corroborated by kymars (K1-K10, dial)
/// and jayphen (the K11 bit).
public struct BitmaskReportParser {
    public static let reportID: UInt8 = 0x02
    public static let buttonMarker: UInt8 = 0xF0
    public static let statusMarker: UInt8 = 0xF2
    /// The dial lives at byte 7, so shorter frames cannot be fully decoded.
    public static let minimumFrameLength = 8

    private static let bitMap: [(byte: Int, mask: UInt8, button: Button)] = [
        (2, 0x01, .b1), (2, 0x02, .b2), (2, 0x04, .b3), (2, 0x08, .b4),
        (2, 0x10, .b5), (2, 0x20, .b6), (2, 0x40, .b7), (2, 0x80, .b8),
        (3, 0x01, .b9), (3, 0x02, .b10), (3, 0x04, .dialClick),
        (7, 0x01, .dialCW), (7, 0x02, .dialCCW),
    ]

    /// Rotation is momentary with no release, so it pulses instead of pressing.
    private static let pulseButtons: Set<Button> = [.dialCW, .dialCCW]

    private var currentlyPressed: Set<Button> = []

    public init() {}

    public static func isStatusFrame(bytes: [UInt8]) -> Bool {
        bytes.count > 1 && bytes[1] == statusMarker
    }

    public mutating func parse(reportID: UInt8, bytes: [UInt8]) -> [ButtonEvent] {
        guard reportID == Self.reportID else { return [] }
        guard bytes.count >= Self.minimumFrameLength else { return [] }
        guard bytes[1] == Self.buttonMarker else { return [] }

        var current: Set<Button> = []
        for entry in Self.bitMap where bytes[entry.byte] & entry.mask != 0 {
            current.insert(entry.button)
        }

        let now = Date()
        var events: [ButtonEvent] = []

        for button in current.subtracting(currentlyPressed) {
            let kind: ButtonEventKind = Self.pulseButtons.contains(button) ? .pulse : .pressed
            events.append(ButtonEvent(button: button, kind: kind, timestamp: now))
        }
        for button in currentlyPressed.subtracting(current) where !Self.pulseButtons.contains(button) {
            events.append(ButtonEvent(button: button, kind: .released, timestamp: now))
        }

        // Edge-triggering also absorbs the repeated frames K11 emits while held.
        currentlyPressed = current.subtracting(Self.pulseButtons)
        return events
    }
}
