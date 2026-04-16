import Foundation
import AppKit

public struct AppLaunchAction: ActionExecutor {
    public let bundleId: String
    public init(bundleId: String) { self.bundleId = bundleId }

    public enum Error: Swift.Error, Equatable { case bundleNotFound }

    public func execute() throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            throw Error.bundleNotFound
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, error in
            if let error {
                ActionLog.logger.error("openApplication failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
