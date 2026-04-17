import Foundation
import os

public final class ActionDispatcher {
    public let resolver: ProfileResolver
    private let sink: (Action) -> Void
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "Dispatcher")

    /// - Parameters:
    ///   - resolver: resolves the active profile per `handle(event:)` call,
    ///               combining manual overrides, app overrides, and the base
    ///               profile. Ownership stays with the dispatcher so callers
    ///               reach it via `dispatcher.resolver.*`.
    ///   - sink: where to send resolved actions. Production wiring calls
    ///           `Self.executor(for:).execute()`; tests inject a recording closure.
    public init(resolver: ProfileResolver, sink: @escaping (Action) -> Void) {
        self.resolver = resolver
        self.sink = sink
    }

    public func reload(config: Config) { resolver.reload(config: config) }

    public func handle(event: ButtonEvent) {
        guard event.kind != .released else { return }

        guard let profile = resolver.currentProfile() else {
            log.error("no active profile resolvable")
            return
        }
        guard let wrapped = profile.bindings[event.button], let action = wrapped else { return }
        sink(action)
    }

    public static func executor(for action: Action) -> ActionExecutor {
        switch action {
        case .keystroke(let keys):          return KeystrokeAction(keys: keys)
        case .shell(let command):           return ShellAction(command: command)
        case .appLaunch(let bundleId):      return AppLaunchAction(bundleId: bundleId)
        case .applescript(let source):      return AppleScriptAction(source: source)
        case .text(let string):             return TextAction(string: string)
        case .system(let kind):             return SystemActionExecutor(kind: kind)
        case .scroll(let dir, let amount):  return ScrollAction(direction: dir, amount: amount)
        case .smoothScroll(let dir, let p): return SmoothScrollAction(direction: dir, pixels: p)
        }
    }
}
