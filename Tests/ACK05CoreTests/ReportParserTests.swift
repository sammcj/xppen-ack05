import XCTest
@testable import ACK05Core

final class ReportParserTests: XCTestCase {

    func makeFrame(id: UInt8 = 0xF0, b2: UInt8 = 0, b3: UInt8 = 0, b7: UInt8 = 0) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: 32)
        frame[0] = 0x00       // padding / report body
        frame[1] = id
        frame[2] = b2
        frame[3] = b3
        frame[7] = b7
        return frame
    }

    func test_noInput_noEvents() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame())
        XCTAssertEqual(events, [])
    }

    func test_b1_pressedOnce() {
        var parser = ReportParser()
        let frame = makeFrame(b2: 0x01)
        let events = parser.parse(reportID: 0xF0, bytes: frame)
        XCTAssertEqual(events.map(\.button), [.b1])
        XCTAssertEqual(events.map(\.kind), [.pressed])
    }

    func test_b1_pressedThenReleased() {
        var parser = ReportParser()
        _ = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x01))
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x00))
        XCTAssertEqual(events.map(\.button), [.b1])
        XCTAssertEqual(events.map(\.kind), [.released])
    }

    func test_b1_pressedTwice_emitsOnlyOnEdge() {
        var parser = ReportParser()
        _ = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x01))
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x01))
        XCTAssertEqual(events, [])
    }

    func test_allTenButtons_bitMap() {
        var parser = ReportParser()
        let frame = makeFrame(b2: 0xFF, b3: 0x03)
        let events = parser.parse(reportID: 0xF0, bytes: frame)
        XCTAssertEqual(Set(events.map(\.button)),
                       Set([.b1, .b2, .b3, .b4, .b5, .b6, .b7, .b8, .b9, .b10]))
        XCTAssertTrue(events.allSatisfy { $0.kind == .pressed })
    }

    func test_dialCW_pulse() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b7: 0x01))
        XCTAssertEqual(events.map(\.button), [.dialCW])
        XCTAssertEqual(events.map(\.kind), [.pulse])
    }

    func test_dialCCW_pulse() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b7: 0x02))
        XCTAssertEqual(events.map(\.button), [.dialCCW])
        XCTAssertEqual(events.map(\.kind), [.pulse])
    }

    func test_wrongReportID_ignored() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0x01, bytes: makeFrame(id: 0x01, b2: 0x01))
        XCTAssertEqual(events, [])
    }

    func test_shortFrame_ignored() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: [0x00, 0xF0, 0x01])
        XCTAssertEqual(events, [])
    }
}
