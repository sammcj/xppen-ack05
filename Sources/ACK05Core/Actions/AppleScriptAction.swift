import Foundation

public struct AppleScriptAction: ActionExecutor {
    public let source: String
    public init(source: String) { self.source = source }

    public enum Error: Swift.Error {
        case compileOrRuntime(NSDictionary)
    }

    public func execute() throws {
        guard let script = NSAppleScript(source: source) else {
            throw Error.compileOrRuntime([:])
        }
        var errorInfo: NSDictionary?
        _ = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            ActionLog.logger.error("applescript error: \(errorInfo, privacy: .public)")
            throw Error.compileOrRuntime(errorInfo)
        }
    }
}
