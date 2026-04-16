import Foundation
import CoreGraphics

public struct ScrollAction: ActionExecutor {
    public let direction: ScrollDirection
    public let amount: Int
    public init(direction: ScrollDirection, amount: Int) {
        self.direction = direction
        self.amount = amount
    }

    public func execute() throws {
        let vertical: Int32
        let horizontal: Int32
        switch direction {
        case .up:    vertical = Int32(amount);     horizontal = 0
        case .down:  vertical = Int32(-amount);    horizontal = 0
        case .right: vertical = 0;                 horizontal = Int32(amount)
        case .left:  vertical = 0;                 horizontal = Int32(-amount)
        }
        let event = CGEvent(scrollWheelEvent2Source: nil,
                            units: .line,
                            wheelCount: 2,
                            wheel1: vertical,
                            wheel2: horizontal,
                            wheel3: 0)
        event?.post(tap: .cghidEventTap)
    }
}
