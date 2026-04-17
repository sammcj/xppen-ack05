import Foundation

public enum ScrollDirection: String, Codable, Sendable { case up, down, left, right }

public enum SystemActionKind: String, Codable, Sendable {
    case missionControl, showDesktop, launchpad
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown
    case playPause, nextTrack, previousTrack
}

public enum Action: Codable, Sendable, Equatable {
    case keystroke(keys: [String])
    case shell(command: String)
    case appLaunch(bundleId: String)
    case applescript(source: String)
    case text(string: String)
    case system(SystemActionKind)
    case scroll(direction: ScrollDirection, amount: Int)
    /// Smooth trackpad-style scroll: fires a curve of pixel-unit continuous
    /// scroll events across ~200 ms per dial tick, giving an inertial feel.
    /// `pixels` is the total distance covered per tick.
    case smoothScroll(direction: ScrollDirection, pixels: Int)

    private enum CodingKeys: String, CodingKey {
        case type, keys, command, bundleId, source, string, action, direction, amount, pixels
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "keystroke":   self = .keystroke(keys: try c.decode([String].self, forKey: .keys))
        case "shell":       self = .shell(command: try c.decode(String.self, forKey: .command))
        case "appLaunch":   self = .appLaunch(bundleId: try c.decode(String.self, forKey: .bundleId))
        case "applescript": self = .applescript(source: try c.decode(String.self, forKey: .source))
        case "text":        self = .text(string: try c.decode(String.self, forKey: .string))
        case "system":      self = .system(try c.decode(SystemActionKind.self, forKey: .action))
        case "scroll":      self = .scroll(direction: try c.decode(ScrollDirection.self, forKey: .direction),
                                            amount: try c.decode(Int.self, forKey: .amount))
        case "smoothScroll":
            self = .smoothScroll(direction: try c.decode(ScrollDirection.self, forKey: .direction),
                                 pixels: try c.decode(Int.self, forKey: .pixels))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c,
                debugDescription: "unknown action type: \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .keystroke(let keys):
            try c.encode("keystroke", forKey: .type)
            try c.encode(keys, forKey: .keys)
        case .shell(let command):
            try c.encode("shell", forKey: .type)
            try c.encode(command, forKey: .command)
        case .appLaunch(let bundleId):
            try c.encode("appLaunch", forKey: .type)
            try c.encode(bundleId, forKey: .bundleId)
        case .applescript(let source):
            try c.encode("applescript", forKey: .type)
            try c.encode(source, forKey: .source)
        case .text(let string):
            try c.encode("text", forKey: .type)
            try c.encode(string, forKey: .string)
        case .system(let kind):
            try c.encode("system", forKey: .type)
            try c.encode(kind, forKey: .action)
        case .scroll(let dir, let amount):
            try c.encode("scroll", forKey: .type)
            try c.encode(dir, forKey: .direction)
            try c.encode(amount, forKey: .amount)
        case .smoothScroll(let dir, let pixels):
            try c.encode("smoothScroll", forKey: .type)
            try c.encode(dir, forKey: .direction)
            try c.encode(pixels, forKey: .pixels)
        }
    }
}

public struct AppOverride: Codable, Sendable, Equatable {
    public let bundleId: String
    public let profileId: String
    public init(bundleId: String, profileId: String) {
        self.bundleId = bundleId
        self.profileId = profileId
    }
}

public struct Profile: Codable, Sendable, Equatable {
    public let id: String
    public var name: String
    /// Nullable value means "unbound" — the button is present but does nothing.
    public var bindings: [Button: Action?]

    public init(id: String, name: String, bindings: [Button: Action?]) {
        self.id = id
        self.name = name
        self.bindings = bindings
    }
}

public struct Config: Codable, Sendable, Equatable {
    public var version: Int
    public var activeProfileId: String
    public var profileCycleButton: Button?
    public var appOverrides: [AppOverride]
    public var profiles: [Profile]

    public init(version: Int,
                activeProfileId: String,
                profileCycleButton: Button?,
                appOverrides: [AppOverride],
                profiles: [Profile]) {
        self.version = version
        self.activeProfileId = activeProfileId
        self.profileCycleButton = profileCycleButton
        self.appOverrides = appOverrides
        self.profiles = profiles
    }
}
