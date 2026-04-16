import XCTest
@testable import ACK05Core

final class ActionDispatcherTests: XCTestCase {

    func test_dispatch_usesActiveProfileBinding() {
        let profile = Profile(id: "p", name: "P", bindings: [.b1: .shell(command: "true")])
        let config = Config(version: 1,
                            activeProfileId: "p",
                            profileCycleButton: nil,
                            appOverrides: [],
                            profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { action in
            dispatched.append(action)
        }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .pressed))
        XCTAssertEqual(dispatched, [.shell(command: "true")])
    }

    func test_dispatch_releaseEventIgnored() {
        let profile = Profile(id: "p", name: "P", bindings: [.b1: .shell(command: "true")])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .released))
        XCTAssertEqual(dispatched, [])
    }

    func test_dispatch_unboundButton_emitsNothing() {
        let profile = Profile(id: "p", name: "P", bindings: [:])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .pressed))
        XCTAssertEqual(dispatched, [])
    }

    func test_dispatch_pulseFires_once() {
        let profile = Profile(id: "p", name: "P", bindings: [.dialCW: .scroll(direction: .up, amount: 3)])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .dialCW, kind: .pulse))
        XCTAssertEqual(dispatched, [.scroll(direction: .up, amount: 3)])
    }
}
