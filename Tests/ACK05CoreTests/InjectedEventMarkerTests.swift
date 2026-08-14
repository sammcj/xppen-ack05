import XCTest
import CoreGraphics
@testable import ACK05Core

final class InjectedEventMarkerTests: XCTestCase {
    private func makeEvent() -> CGEvent {
        let source = CGEventSource(stateID: .privateState)
        return CGEvent(keyboardEventSource: source, virtualKey: 0x00, keyDown: true)!
    }

    func testUnstampedEventIsNotOurs() {
        XCTAssertFalse(InjectedEventMarker.isOurs(makeEvent()))
    }

    func testStampedEventIsOurs() {
        let event = makeEvent()
        InjectedEventMarker.stamp(event)
        XCTAssertTrue(InjectedEventMarker.isOurs(event))
    }

    func testStampSurvivesFlagAndKeycodeMutation() {
        let event = makeEvent()
        InjectedEventMarker.stamp(event)
        event.flags = [.maskControl, .maskShift]
        event.setIntegerValueField(.keyboardEventKeycode, value: 0x01)
        XCTAssertTrue(InjectedEventMarker.isOurs(event))
    }

    func testMarkerFieldIsWhatSuppressorReads() {
        let event = makeEvent()
        InjectedEventMarker.stamp(event)
        XCTAssertEqual(event.getIntegerValueField(.eventSourceUserData), InjectedEventMarker.value)
    }
}
