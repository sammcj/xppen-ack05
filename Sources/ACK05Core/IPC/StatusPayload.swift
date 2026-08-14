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
    /// Which transport is live. Optional so older `status.json` files still decode.
    public let inputPath: ACK05InputDevice.Path?
    /// Without Input Monitoring the daemon still matches the device, so
    /// `connected` is true while no report ever arrives. The UI needs to be
    /// able to tell the user that, rather than showing a dead-but-happy state.
    public let inputMonitoring: Permissions.Access?
    /// Without Accessibility the `CGEventTap` cannot be created, so on the
    /// Bluetooth path the device's own scancodes reach the focused app on top
    /// of whatever action fires. That corrupts input rather than merely
    /// disabling a feature, so it needs to be visible.
    public let accessibility: Permissions.Access?

    /// Same snapshot, restamped. Used by the heartbeat; hand-copying the
    /// initialiser there silently dropped every field added later.
    public func refreshed(at date: Date) -> StatusPayload {
        StatusPayload(generatedAt: date,
                      daemonPID: daemonPID,
                      connected: connected,
                      activeProfileID: activeProfileID,
                      activeProfileName: activeProfileName,
                      manualOverrideActive: manualOverrideActive,
                      frontmostBundleID: frontmostBundleID,
                      profiles: profiles,
                      lastError: lastError,
                      lastPressedButton: lastPressedButton,
                      lastPressedAt: lastPressedAt,
                      inputPath: inputPath,
                      inputMonitoring: inputMonitoring,
                      accessibility: accessibility)
    }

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
                lastPressedAt: Date? = nil,
                inputPath: ACK05InputDevice.Path? = nil,
                inputMonitoring: Permissions.Access? = nil,
                accessibility: Permissions.Access? = nil) {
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
        self.inputPath = inputPath
        self.inputMonitoring = inputMonitoring
        self.accessibility = accessibility
    }
}

/// `JSONEncoder`'s built-in `.iso8601` strategy truncates to whole seconds,
/// which is useless for `lastPressedAt`: the UI only glows a key if the press
/// is under 0.5 s old, and truncation alone can make it look up to 1 s stale.
public enum StatusDateCoding {
    // ISO8601DateFormatter is documented as thread-safe.
    nonisolated(unsafe) private static let precise: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    nonisolated(unsafe) private static let wholeSeconds: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    public static func configure(_ encoder: JSONEncoder) {
        encoder.dateEncodingStrategy = .custom { date, enc in
            var container = enc.singleValueContainer()
            try container.encode(precise.string(from: date))
        }
    }

    /// Falls back to the whole-second format so a `status.json` written by an
    /// older daemon still decodes.
    public static func configure(_ decoder: JSONDecoder) {
        decoder.dateDecodingStrategy = .custom { dec in
            let text = try dec.singleValueContainer().decode(String.self)
            if let date = precise.date(from: text) ?? wholeSeconds.date(from: text) {
                return date
            }
            throw DecodingError.dataCorrupted(
                .init(codingPath: dec.codingPath, debugDescription: "unparseable date: \(text)")
            )
        }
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
