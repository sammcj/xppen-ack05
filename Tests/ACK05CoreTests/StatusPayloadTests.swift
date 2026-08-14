import XCTest
@testable import ACK05Core

final class StatusPayloadTests: XCTestCase {
    private func makePayload(generatedAt: Date = Date(),
                             lastPressedAt: Date? = nil) -> StatusPayload {
        StatusPayload(
            generatedAt: generatedAt,
            daemonPID: 1234,
            connected: true,
            activeProfileID: "default",
            activeProfileName: "Default",
            manualOverrideActive: false,
            frontmostBundleID: "com.apple.Safari",
            profiles: [.init(id: "default", name: "Default")],
            lastError: nil,
            lastPressedButton: .b5,
            lastPressedAt: lastPressedAt,
            inputPath: .vendorBitmask,
            inputMonitoring: .granted
        )
    }

    private func roundTrip(_ payload: StatusPayload) throws -> StatusPayload {
        let encoder = JSONEncoder()
        StatusDateCoding.configure(encoder)
        let decoder = JSONDecoder()
        StatusDateCoding.configure(decoder)
        return try decoder.decode(StatusPayload.self, from: encoder.encode(payload))
    }

    // MARK: - date precision

    /// The built-in `.iso8601` strategy truncated to whole seconds, which made
    /// a fresh press look up to 1 s old and killed the UI's live-press glow.
    func testSubSecondPrecisionSurvivesRoundTrip() throws {
        let pressedAt = Date(timeIntervalSince1970: 1_760_000_000.732)
        let decoded = try roundTrip(makePayload(lastPressedAt: pressedAt))
        let recovered = try XCTUnwrap(decoded.lastPressedAt)
        XCTAssertEqual(recovered.timeIntervalSince1970,
                       pressedAt.timeIntervalSince1970, accuracy: 0.002)
    }

    /// The glow only fires if the press reads as under 0.5 s old, so a
    /// truncating encoder silently disables it.
    func testFreshPressStillReadsAsFreshAfterEncoding() throws {
        let pressedAt = Date().addingTimeInterval(-0.05)
        let decoded = try roundTrip(makePayload(lastPressedAt: pressedAt))
        let age = Date().timeIntervalSince(try XCTUnwrap(decoded.lastPressedAt))
        XCTAssertLessThan(age, 0.5)
    }

    func testEncodedTimestampCarriesFractionalSeconds() throws {
        let encoder = JSONEncoder()
        StatusDateCoding.configure(encoder)
        let payload = makePayload(generatedAt: Date(timeIntervalSince1970: 1_760_000_000.732))
        let object = try JSONSerialization.jsonObject(
            with: try encoder.encode(payload)) as? [String: Any]
        let stamp = try XCTUnwrap(object?["generatedAt"] as? String)
        XCTAssertTrue(stamp.hasSuffix(".732Z"), "expected fractional seconds, got \(stamp)")
    }

    /// A `status.json` left by an older daemon must still decode.
    func testWholeSecondTimestampsStillDecode() throws {
        let json = """
        {
          "generatedAt": "2026-08-14T01:52:27Z",
          "daemonPID": 1234,
          "connected": true,
          "activeProfileID": "default",
          "activeProfileName": "Default",
          "manualOverrideActive": false,
          "profiles": []
        }
        """
        let decoder = JSONDecoder()
        StatusDateCoding.configure(decoder)
        let decoded = try decoder.decode(StatusPayload.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.daemonPID, 1234)
        XCTAssertNil(decoded.inputPath)
    }

    // MARK: - heartbeat

    /// The heartbeat rebuilt the payload by hand and silently dropped every
    /// field added after it was written.
    func testRefreshedPreservesEveryFieldButTheTimestamp() {
        let original = makePayload(lastPressedAt: Date(timeIntervalSince1970: 1_760_000_000))
        let later = Date(timeIntervalSince1970: 1_760_000_099)
        let refreshed = original.refreshed(at: later)

        XCTAssertEqual(refreshed.generatedAt, later)
        XCTAssertEqual(refreshed.lastPressedButton, original.lastPressedButton)
        XCTAssertEqual(refreshed.lastPressedAt, original.lastPressedAt)
        XCTAssertEqual(refreshed.inputPath, original.inputPath)
        XCTAssertEqual(refreshed.inputMonitoring, original.inputMonitoring)
        XCTAssertEqual(refreshed.frontmostBundleID, original.frontmostBundleID)
        XCTAssertEqual(refreshed.profiles, original.profiles)
        XCTAssertEqual(refreshed.daemonPID, original.daemonPID)
        XCTAssertEqual(refreshed.connected, original.connected)
    }

    /// Guards the whole payload rather than named fields, so a field added
    /// without updating `refreshed(at:)` fails here.
    func testRefreshedEqualsOriginalWhenTimestampUnchanged() {
        let original = makePayload(lastPressedAt: Date(timeIntervalSince1970: 1_760_000_000))
        XCTAssertEqual(original.refreshed(at: original.generatedAt), original)
    }

    // MARK: - transport

    func testOnlyVendorPathReportsDialClick() {
        XCTAssertTrue(ACK05InputDevice.Path.vendorBitmask.supportsDialClick)
        XCTAssertFalse(ACK05InputDevice.Path.keyboardScancode.supportsDialClick)
        XCTAssertFalse(ACK05InputDevice.Path.none.supportsDialClick)
    }
}
