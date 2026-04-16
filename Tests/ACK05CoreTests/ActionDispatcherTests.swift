import XCTest
@testable import ACK05Core

final class ActionDispatcherTests: XCTestCase {

    func makeDispatcher(_ config: Config, sink: @escaping (Action) -> Void) -> ActionDispatcher {
        ActionDispatcher(resolver: ProfileResolver(config: config), sink: sink)
    }

    func test_dispatch_usesActiveProfileBinding() {
        let profile = Profile(id: "p", name: "P", bindings: [.b1: .shell(command: "true")])
        let config = Config(version: 1,
                            activeProfileId: "p",
                            profileCycleButton: nil,
                            appOverrides: [],
                            profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = makeDispatcher(config) { action in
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
        let dispatcher = makeDispatcher(config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .released))
        XCTAssertEqual(dispatched, [])
    }

    func test_dispatch_unboundButton_emitsNothing() {
        let profile = Profile(id: "p", name: "P", bindings: [:])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = makeDispatcher(config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .pressed))
        XCTAssertEqual(dispatched, [])
    }

    func test_dispatch_pulseFires_once() {
        let profile = Profile(id: "p", name: "P", bindings: [.dialCW: .scroll(direction: .up, amount: 3)])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = makeDispatcher(config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .dialCW, kind: .pulse))
        XCTAssertEqual(dispatched, [.scroll(direction: .up, amount: 3)])
    }

    func test_dispatch_appOverrideSwitchesProfile() {
        let base = Profile(id: "base", name: "Base", bindings: [.b1: .shell(command: "echo base")])
        let override = Profile(id: "ps", name: "PS", bindings: [.b1: .shell(command: "echo ps")])
        let config = Config(version: 1,
                            activeProfileId: "base",
                            profileCycleButton: nil,
                            appOverrides: [AppOverride(bundleId: "com.adobe.Photoshop", profileId: "ps")],
                            profiles: [base, override])
        var dispatched: [Action] = []
        let dispatcher = makeDispatcher(config) { dispatched.append($0) }
        dispatcher.resolver.setFrontmostBundle("com.adobe.Photoshop")
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .pressed))
        XCTAssertEqual(dispatched, [.shell(command: "echo ps")])
    }

    func test_dispatch_manualOverrideWins() {
        let base = Profile(id: "base", name: "Base", bindings: [.b1: .shell(command: "echo base")])
        let custom = Profile(id: "custom", name: "Custom", bindings: [.b1: .shell(command: "echo custom")])
        let config = Config(version: 1,
                            activeProfileId: "base",
                            profileCycleButton: nil,
                            appOverrides: [],
                            profiles: [base, custom])
        var dispatched: [Action] = []
        let dispatcher = makeDispatcher(config) { dispatched.append($0) }
        dispatcher.resolver.setManualOverride("custom")
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .pressed))
        XCTAssertEqual(dispatched, [.shell(command: "echo custom")])
    }
}
