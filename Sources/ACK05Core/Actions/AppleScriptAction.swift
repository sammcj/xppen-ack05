import Foundation

public struct AppleScriptAction: ActionExecutor {
    public let source: String
    public init(source: String) { self.source = source }

    public enum Error: Swift.Error {
        case compileOrRuntime(String)
    }

    public func execute() throws {
        guard let script = NSAppleScript(source: source) else {
            throw Error.compileOrRuntime("source could not be compiled")
        }
        var errorInfo: NSDictionary?
        _ = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            let description = String(describing: errorInfo)
            ActionLog.logger.error("applescript error: \(description, privacy: .public)")
            throw Error.compileOrRuntime(description)
        }
    }
}
