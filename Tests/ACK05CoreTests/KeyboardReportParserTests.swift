import XCTest
@testable import ACK05Core

final class KeyboardReportParserTests: XCTestCase {

    func frame(_ mod: UInt8, _ sc1: UInt8 = 0, _ sc2: UInt8 = 0) -> [UInt8] {
        [0x06, mod, sc1, sc2, 0, 0, 0, 0]
    }

    func test_emptyReport_noEvents() {
        var p = KeyboardReportParser()
        XCTAssertEqual(p.parse(reportID: 0x06, bytes: frame(0, 0)), [])
    }

    func test_ctrlO_mapsToB1() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x01, 0x12))
        XCTAssertEqual(e.map(\.button), [.b1])
        XCTAssertEqual(e.map(\.kind), [.pressed])
    }

    func test_ctrlN_mapsToB2() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x01, 0x11))
        XCTAssertEqual(e.map(\.button), [.b2])
    }

    func test_f5NoMod_mapsToB3() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x00, 0x3E))
        XCTAssertEqual(e.map(\.button), [.b3])
    }

    func test_shiftOnly_mapsToB4() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x02))
        XCTAssertEqual(e.map(\.button), [.b4])
    }

    func test_ctrlOnly_mapsToB5() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x01))
        XCTAssertEqual(e.map(\.button), [.b5])
    }

    func test_altOnly_mapsToB6() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x04))
        XCTAssertEqual(e.map(\.button), [.b6])
    }

    func test_ctrlS_mapsToB7() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x01, 0x16))
        XCTAssertEqual(e.map(\.button), [.b7])
    }

    func test_ctrlZ_mapsToB8_notB10() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x01, 0x1D))
        XCTAssertEqual(e.map(\.button), [.b8])
    }

    func test_space_mapsToB9() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x00, 0x2C))
        XCTAssertEqual(e.map(\.button), [.b9])
    }

    func test_ctrlShiftZ_mapsToB10_notB8() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x03, 0x1D))
        XCTAssertEqual(e.map(\.button), [.b10])
    }

    func test_dialCW_pulseOnly() {
        var p = KeyboardReportParser()
        let pressEvents = p.parse(reportID: 0x06, bytes: frame(0x01, 0x57))
        let releaseEvents = p.parse(reportID: 0x06, bytes: frame(0x00, 0x00))
        XCTAssertEqual(pressEvents.map(\.button), [.dialCW])
        XCTAssertEqual(pressEvents.map(\.kind), [.pulse])
        XCTAssertEqual(releaseEvents, [])  // no release event for pulse buttons
    }

    func test_dialCCW_pulseOnly() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x01, 0x56))
        XCTAssertEqual(e.map(\.button), [.dialCCW])
        XCTAssertEqual(e.map(\.kind), [.pulse])
    }

    func test_pressThenRelease_emitsBoth() {
        var p = KeyboardReportParser()
        _ = p.parse(reportID: 0x06, bytes: frame(0x01, 0x12))
        let e = p.parse(reportID: 0x06, bytes: frame(0x00, 0x00))
        XCTAssertEqual(e.map(\.button), [.b1])
        XCTAssertEqual(e.map(\.kind), [.released])
    }

    func test_repeatedSameReport_noDoubleFire() {
        var p = KeyboardReportParser()
        _ = p.parse(reportID: 0x06, bytes: frame(0x01, 0x12))
        let e = p.parse(reportID: 0x06, bytes: frame(0x01, 0x12))
        XCTAssertEqual(e, [])
    }

    func test_unknownScancode_ignored() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: frame(0x01, 0xFF))
        XCTAssertEqual(e, [])
    }

    func test_wrongReportID_ignored() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x07, bytes: frame(0x01, 0x12))
        XCTAssertEqual(e, [])
    }

    func test_shortFrame_ignored() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: [0x06, 0x01, 0x12])
        XCTAssertEqual(e, [])
    }

    func test_twoKeysPressedTogether_bothEmitted() {
        var p = KeyboardReportParser()
        let e = p.parse(reportID: 0x06, bytes: [0x06, 0x01, 0x12, 0x11, 0, 0, 0, 0])
        XCTAssertEqual(Set(e.map(\.button)), Set([.b1, .b2]))
    }
}
