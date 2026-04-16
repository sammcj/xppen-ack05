import Foundation

public struct ShellAction: ActionExecutor {
    public let command: String
    public init(command: String) { self.command = command }

    public func execute() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        let stderr = Pipe()
        p.standardError = stderr
        try p.run()
        // Fire-and-forget: we don't block on wait. Errors are logged asynchronously.
        p.terminationHandler = { proc in
            if proc.terminationStatus != 0 {
                let data = stderr.fileHandleForReading.readDataToEndOfFile()
                let msg = String(data: data, encoding: .utf8) ?? ""
                ActionLog.logger.error("shell exited \(proc.terminationStatus): \(msg, privacy: .public)")
            }
        }
    }
}
