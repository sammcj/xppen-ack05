import Foundation
import AppKit
import CoreGraphics

public struct SystemActionExecutor: ActionExecutor {
    public let kind: SystemActionKind
    public init(kind: SystemActionKind) { self.kind = kind }

    private func postAuxKey(_ nx: Int32) {
        let down = NSEvent.otherEvent(with: .systemDefined,
                                      location: .zero,
                                      modifierFlags: NSEvent.ModifierFlags(rawValue: 0xA00),
                                      timestamp: 0, windowNumber: 0, context: nil,
                                      subtype: 8,
                                      data1: Int((nx << 16) | (0xA << 8)),
                                      data2: -1)
        let up = NSEvent.otherEvent(with: .systemDefined,
                                    location: .zero,
                                    modifierFlags: NSEvent.ModifierFlags(rawValue: 0xB00),
                                    timestamp: 0, windowNumber: 0, context: nil,
                                    subtype: 8,
                                    data1: Int((nx << 16) | (0xB << 8)),
                                    data2: -1)
        down?.cgEvent?.post(tap: .cghidEventTap)
        up?.cgEvent?.post(tap: .cghidEventTap)
    }

    public func execute() throws {
        switch kind {
        case .missionControl: try ShellAction(command: "open -a 'Mission Control'").execute()
        case .showDesktop:    try ShellAction(command: "open -a 'Mission Control' --args 1").execute()
        case .launchpad:      try ShellAction(command: "open -a Launchpad").execute()
        case .volumeUp:       postAuxKey(0)
        case .volumeDown:     postAuxKey(1)
        case .mute:           postAuxKey(7)
        case .brightnessUp:   postAuxKey(2)
        case .brightnessDown: postAuxKey(3)
        case .playPause:      postAuxKey(16)
        case .nextTrack:      postAuxKey(17)
        case .previousTrack:  postAuxKey(18)
        }
    }
}
