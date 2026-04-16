import Foundation
import os

public final class ActionDispatcher {
    public var config: Config
    private let sink: (Action) -> Void
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "Dispatcher")

    /// - Parameters:
    ///   - config: the loaded config. Mutate in place via `reload(config:)` for hot-swaps.
    ///   - sink: where to send resolved actions. Production wiring will call
    ///           `Self.executor(for:).execute()`; tests inject a recording closure.
    public init(config: Config, sink: @escaping (Action) -> Void) {
        self.config = config
        self.sink = sink
    }

    public func reload(config: Config) { self.config = config }

    public func handle(event: ButtonEvent) {
        // Skip release edges; actions fire on press or pulse only.
        guard event.kind != .released else { return }

        guard let profile = config.profiles.first(where: { $0.id == config.activeProfileId }) else {
            log.error("active profile \(self.config.activeProfileId, privacy: .public) not found")
            return
        }
        guard let wrapped = profile.bindings[event.button], let action = wrapped else { return }
        sink(action)
    }

    public static func executor(for action: Action) -> ActionExecutor {
        switch action {
        case .keystroke(let keys):         return KeystrokeAction(keys: keys)
        case .shell(let command):          return ShellAction(command: command)
        case .appLaunch(let bundleId):     return AppLaunchAction(bundleId: bundleId)
        case .applescript(let source):     return AppleScriptAction(source: source)
        case .text(let string):            return TextAction(string: string)
        case .system(let kind):            return SystemActionExecutor(kind: kind)
        case .scroll(let dir, let amount): return ScrollAction(direction: dir, amount: amount)
        }
    }
}
