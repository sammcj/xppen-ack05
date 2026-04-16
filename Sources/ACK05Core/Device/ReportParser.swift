import Foundation

/// Parses 32-byte vendor-bitmask reports (ReportID 0xF0) from the ACK05.
///
/// The parser is stateful: it remembers the previous button bits so it can
/// emit edge-triggered `.pressed` / `.released` events. Dial CW/CCW are
/// emitted as `.pulse` because the device reports them as stateless ticks.
public struct ReportParser {
    public static let reportID: UInt8 = 0xF0
    public static let frameLength = 32

    private var previousButtonBits: UInt16 = 0

    public init() {}

    private static let bitOrder: [(Button, Int, Int)] = [
        (.b1,  2, 0x01),
        (.b2,  2, 0x02),
        (.b3,  2, 0x04),
        (.b4,  2, 0x08),
        (.b5,  2, 0x10),
        (.b6,  2, 0x20),
        (.b7,  2, 0x40),
        (.b8,  2, 0x80),
        (.b9,  3, 0x01),
        (.b10, 3, 0x02),
    ]

    public mutating func parse(reportID: UInt8, bytes: [UInt8]) -> [ButtonEvent] {
        guard reportID == Self.reportID else { return [] }
        guard bytes.count >= Self.frameLength else { return [] }

        let now = Date()
        var events: [ButtonEvent] = []

        var currentBits: UInt16 = 0
        for (index, (_, byte, mask)) in Self.bitOrder.enumerated() {
            if bytes[byte] & UInt8(mask) != 0 {
                currentBits |= UInt16(1 << index)
            }
        }

        let transitions = currentBits ^ previousButtonBits
        for (index, (button, _, _)) in Self.bitOrder.enumerated() {
            let mask = UInt16(1 << index)
            if transitions & mask != 0 {
                let pressed = currentBits & mask != 0
                events.append(ButtonEvent(button: button,
                                          kind: pressed ? .pressed : .released,
                                          timestamp: now))
            }
        }
        previousButtonBits = currentBits

        // Dial pulses (stateless)
        if bytes[7] & 0x01 != 0 {
            events.append(ButtonEvent(button: .dialCW, kind: .pulse, timestamp: now))
        }
        if bytes[7] & 0x02 != 0 {
            events.append(ButtonEvent(button: .dialCCW, kind: .pulse, timestamp: now))
        }

        return events
    }
}
