import Foundation

public enum Button: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case b1, b2, b3, b4, b5, b6, b7, b8, b9, b10
    case dialCW, dialCCW, dialClick
}

public enum ButtonEventKind: Sendable, Equatable {
    case pressed
    case released
    case pulse
}

public struct ButtonEvent: Sendable, Equatable {
    public let button: Button
    public let kind: ButtonEventKind
    public let timestamp: Date

    public init(button: Button, kind: ButtonEventKind, timestamp: Date = Date()) {
        self.button = button
        self.kind = kind
        self.timestamp = timestamp
    }
}
