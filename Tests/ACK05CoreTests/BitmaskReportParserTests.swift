import XCTest
@testable import ACK05Core

/// Frames are the real ones captured from hardware on 2026-08-14 via
/// `scripts/spike-usb-bitmask.swift` and `scripts/probe-k11-bitmask.swift`.
final class BitmaskReportParserTests: XCTestCase {

    /// Builds a 32-byte vendor frame with the given payload bytes set.
    private func frame(_ overrides: [Int: UInt8]) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: 32)
        bytes[0] = BitmaskReportParser.reportID
        bytes[1] = BitmaskReportParser.buttonMarker
        for (index, value) in overrides { bytes[index] = value }
        return bytes
    }

    private func parse(_ parser: inout BitmaskReportParser, _ bytes: [UInt8]) -> [ButtonEvent] {
        parser.parse(reportID: BitmaskReportParser.reportID, bytes: bytes)
    }

    // MARK: button bits

    func testEachButtonBitMapsToItsButton() {
        let cases: [(Int, UInt8, Button)] = [
            (2, 0x01, .b1), (2, 0x02, .b2), (2, 0x04, .b3), (2, 0x08, .b4),
            (2, 0x10, .b5), (2, 0x20, .b6), (2, 0x40, .b7), (2, 0x80, .b8),
            (3, 0x01, .b9), (3, 0x02, .b10), (3, 0x04, .dialClick),
        ]
        for (byte, mask, expected) in cases {
            var parser = BitmaskReportParser()
            let events = parse(&parser, frame([byte: mask]))
            XCTAssertEqual(events.map(\.button), [expected], "byte \(byte) mask \(mask)")
            XCTAssertEqual(events.map(\.kind), [.pressed])
        }
    }

    func testRealK7FrameFromHardware() {
        // 02 f0 40 00 ... captured while pressing K7
        var parser = BitmaskReportParser()
        let events = parse(&parser, frame([2: 0x40]))
        XCTAssertEqual(events.map(\.button), [.b7])
    }

    func testDialClickIsReported() {
        // The keyboard path cannot see K11 at all; this is the whole point of
        // the vendor path, so it gets its own test.
        var parser = BitmaskReportParser()
        let events = parse(&parser, frame([3: 0x04]))
        XCTAssertEqual(events.map(\.button), [.dialClick])
        XCTAssertEqual(events.map(\.kind), [.pressed])
    }

    // MARK: press and release edges

    func testReleaseEmittedWhenBitClears() {
        var parser = BitmaskReportParser()
        _ = parse(&parser, frame([2: 0x01]))
        let events = parse(&parser, frame([:]))
        XCTAssertEqual(events.map(\.button), [.b1])
        XCTAssertEqual(events.map(\.kind), [.released])
    }

    func testHeldButtonDoesNotRepeat() {
        // K11 emits repeated frames while held; edge-triggering must absorb them.
        var parser = BitmaskReportParser()
        XCTAssertEqual(parse(&parser, frame([3: 0x04])).count, 1)
        XCTAssertEqual(parse(&parser, frame([3: 0x04])).count, 0)
        XCTAssertEqual(parse(&parser, frame([3: 0x04])).count, 0)
        XCTAssertEqual(parse(&parser, frame([:])).map(\.kind), [.released])
    }

    func testSimultaneousButtonsBothReported() {
        var parser = BitmaskReportParser()
        let events = parse(&parser, frame([2: 0x01 | 0x80, 3: 0x02]))
        XCTAssertEqual(Set(events.map(\.button)), [.b1, .b8, .b10])
        XCTAssertTrue(events.allSatisfy { $0.kind == .pressed })
    }

    func testPartialReleaseOnlyReleasesTheClearedBit() {
        var parser = BitmaskReportParser()
        _ = parse(&parser, frame([2: 0x01 | 0x02]))
        let events = parse(&parser, frame([2: 0x01]))
        XCTAssertEqual(events.map(\.button), [.b2])
        XCTAssertEqual(events.map(\.kind), [.released])
    }

    // MARK: dial

    func testDialDirectionsArePulses() {
        var parser = BitmaskReportParser()
        let cw = parse(&parser, frame([7: 0x01]))
        XCTAssertEqual(cw.map(\.button), [.dialCW])
        XCTAssertEqual(cw.map(\.kind), [.pulse])

        let ccw = parse(&parser, frame([7: 0x02]))
        XCTAssertEqual(ccw.map(\.button), [.dialCCW])
        XCTAssertEqual(ccw.map(\.kind), [.pulse])
    }

    func testDialNeverEmitsRelease() {
        var parser = BitmaskReportParser()
        _ = parse(&parser, frame([7: 0x01]))
        XCTAssertTrue(parse(&parser, frame([:])).isEmpty)
    }

    func testRepeatedDialTicksEachPulse() {
        // Rotation produces a run of identical frames, one per detent, and every
        // one of them must fire — unlike a held button.
        var parser = BitmaskReportParser()
        for _ in 0..<4 {
            XCTAssertEqual(parse(&parser, frame([7: 0x02])).map(\.kind), [.pulse])
        }
    }

    func testDialAndButtonTogether() {
        var parser = BitmaskReportParser()
        let events = parse(&parser, frame([2: 0x01, 7: 0x01]))
        XCTAssertEqual(Set(events.map(\.button)), [.b1, .dialCW])
    }

    // MARK: frame rejection

    func testWrongReportIDIgnored() {
        var parser = BitmaskReportParser()
        XCTAssertTrue(parser.parse(reportID: 0x06, bytes: frame([2: 0x01])).isEmpty)
    }

    func testMissingButtonMarkerIgnored() {
        var parser = BitmaskReportParser()
        var bytes = frame([2: 0x01])
        bytes[1] = 0x00
        XCTAssertTrue(parse(&parser, bytes).isEmpty)
    }

    func testStatusFrameIgnoredByParser() {
        var parser = BitmaskReportParser()
        var bytes = frame([2: 0xFF])
        bytes[1] = BitmaskReportParser.statusMarker
        XCTAssertTrue(parse(&parser, bytes).isEmpty)
    }

    func testStatusFrameDetected() {
        var bytes = frame([:])
        bytes[1] = BitmaskReportParser.statusMarker
        XCTAssertTrue(BitmaskReportParser.isStatusFrame(bytes: bytes))
        XCTAssertFalse(BitmaskReportParser.isStatusFrame(bytes: frame([:])))
    }

    func testShortFrameIgnored() {
        var parser = BitmaskReportParser()
        let short: [UInt8] = [BitmaskReportParser.reportID, BitmaskReportParser.buttonMarker, 0x01]
        XCTAssertTrue(parse(&parser, short).isEmpty)
    }

    func testEmptyFrameProducesNothing() {
        var parser = BitmaskReportParser()
        XCTAssertTrue(parse(&parser, frame([:])).isEmpty)
    }

    func testUnknownBitsIgnored() {
        // Byte 3 bit 0x08 and beyond are unassigned; they must not crash or
        // produce phantom events.
        var parser = BitmaskReportParser()
        XCTAssertTrue(parse(&parser, frame([3: 0x80, 4: 0xFF, 5: 0xFF])).isEmpty)
    }

    // MARK: mode switch packet

    func testModeSwitchPacketMatchesSniffedBytes() {
        // Byte-for-byte identical to the packet kymars sniffed from XP-Pen's own
        // driver. If this ever changes, bitmask mode silently stops working.
        XCTAssertEqual(VendorInputDevice.modeSwitchPacket,
                       [0x02, 0xb0, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
    }
}
