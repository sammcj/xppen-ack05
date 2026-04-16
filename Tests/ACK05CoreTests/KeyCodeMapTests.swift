import XCTest
import CoreGraphics
@testable import ACK05Core

final class KeyCodeMapTests: XCTestCase {
    func test_letter() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "a"), 0x00)
    }
    func test_letterCaseInsensitive() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "Z"), 0x06)
    }
    func test_modifier_cmd() {
        XCTAssertNotNil(KeyCodeMap.modifierFlag(for: "cmd"))
    }
    func test_modifier_command_alias() {
        XCTAssertEqual(KeyCodeMap.modifierFlag(for: "command"), KeyCodeMap.modifierFlag(for: "cmd"))
    }
    func test_functionKey_f14() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "f14"), 0x6B)
    }
    func test_functionKey_f23() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "f23"), 0x5D)
    }
    func test_unknown_nil() {
        XCTAssertNil(KeyCodeMap.keyCode(for: "blorp"))
    }
    func test_partition_keysAndModifiers() {
        let parts = KeyCodeMap.partition(["cmd", "shift", "z"])
        XCTAssertEqual(parts.modifiers.count, 2)
        XCTAssertEqual(parts.keys, [0x06])
    }
}
