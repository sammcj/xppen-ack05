import Foundation

/// Snapshot of the daemon's state, serialized to `status.json` for the UI to read.
/// Updated on every state change and on a 1 s heartbeat so stale-detection works.
public struct StatusPayload: Codable, Equatable, Sendable {
    public let generatedAt: Date
    public let daemonPID: Int32
    public let connected: Bool
    public let activeProfileID: String
    public let activeProfileName: String
    public let manualOverrideActive: Bool
    public let frontmostBundleID: String?
    public let profiles: [ProfileSummary]
    public let lastError: String?
    /// Most recently pressed (or pulsed) button. UI uses this to animate a
    /// visual "live press" indicator. Stays set between presses; UI decides
    /// freshness via `lastPressedAt`.
    public let lastPressedButton: Button?
    public let lastPressedAt: Date?

    public struct ProfileSummary: Codable, Equatable, Sendable {
        public let id: String
        public let name: String
        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public init(generatedAt: Date,
                daemonPID: Int32,
                connected: Bool,
                activeProfileID: String,
                activeProfileName: String,
                manualOverrideActive: Bool,
                frontmostBundleID: String?,
                profiles: [ProfileSummary],
                lastError: String?,
                lastPressedButton: Button? = nil,
                lastPressedAt: Date? = nil) {
        self.generatedAt = generatedAt
        self.daemonPID = daemonPID
        self.connected = connected
        self.activeProfileID = activeProfileID
        self.activeProfileName = activeProfileName
        self.manualOverrideActive = manualOverrideActive
        self.frontmostBundleID = frontmostBundleID
        self.profiles = profiles
        self.lastError = lastError
        self.lastPressedButton = lastPressedButton
        self.lastPressedAt = lastPressedAt
    }
}

public enum StatusPath {
    public static var defaultURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = appSupport.appendingPathComponent("ack05", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("status.json")
    }
}
