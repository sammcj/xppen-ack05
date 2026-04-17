import XCTest
@testable import ACK05Core

final class ActionCodableTests: XCTestCase {

    func roundTrip(_ action: Action) throws -> Action {
        let data = try JSONEncoder().encode(action)
        return try JSONDecoder().decode(Action.self, from: data)
    }

    func test_keystroke() throws {
        XCTAssertEqual(try roundTrip(.keystroke(keys: ["cmd", "z"])), .keystroke(keys: ["cmd", "z"]))
    }
    func test_shell() throws {
        XCTAssertEqual(try roundTrip(.shell(command: "say hi")), .shell(command: "say hi"))
    }
    func test_appLaunch() throws {
        XCTAssertEqual(try roundTrip(.appLaunch(bundleId: "com.apple.Safari")),
                       .appLaunch(bundleId: "com.apple.Safari"))
    }
    func test_applescript() throws {
        XCTAssertEqual(try roundTrip(.applescript(source: "tell application \"Finder\" to activate")),
                       .applescript(source: "tell application \"Finder\" to activate"))
    }
    func test_text() throws {
        XCTAssertEqual(try roundTrip(.text(string: "hello")), .text(string: "hello"))
    }
    func test_system() throws {
        XCTAssertEqual(try roundTrip(.system(.missionControl)), .system(.missionControl))
    }
    func test_scroll() throws {
        XCTAssertEqual(try roundTrip(.scroll(direction: .up, amount: 3)),
                       .scroll(direction: .up, amount: 3))
    }
    func test_smoothScroll() throws {
        XCTAssertEqual(try roundTrip(.smoothScroll(direction: .down, pixels: 80)),
                       .smoothScroll(direction: .down, pixels: 80))
    }
    func test_unknownType_rejects() {
        let bad = #"{"type":"telepathy","subject":"user"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try JSONDecoder().decode(Action.self, from: bad))
    }
}
