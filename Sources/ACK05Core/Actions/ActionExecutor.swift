import Foundation
import os

public protocol ActionExecutor {
    func execute() throws
}

enum ActionLog {
    static let logger = Logger(subsystem: "dev.sodae.ack05", category: "Action")
}
