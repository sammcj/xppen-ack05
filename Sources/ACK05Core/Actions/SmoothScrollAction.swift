import Foundation
import CoreGraphics

/// Posts a curve of pixel-unit continuous scroll-wheel events over ~200 ms so
/// the motion feels like an Apple trackpad's two-finger scroll (momentum
/// rather than discrete line-by-line).
///
/// Dispatches onto a dedicated serial queue so the daemon's main run loop
/// isn't blocked by the per-step sleeps. Multiple rapid dial ticks queue up
/// and play back-to-back, giving an accelerating feel when the user spins
/// the dial quickly.
public struct SmoothScrollAction: ActionExecutor {
    public let direction: ScrollDirection
    /// Total pixel distance to travel per invocation (one dial tick).
    public let pixels: Int

    public init(direction: ScrollDirection, pixels: Int) {
        self.direction = direction
        self.pixels = pixels
    }

    private static let queue = DispatchQueue(label: "dev.sodae.ack05.smoothscroll")
    private static let steps = 10
    private static let duration: TimeInterval = 0.18

    public func execute() throws {
        let dir = direction
        let total = max(pixels, 1)
        Self.queue.async {
            let interval = Self.duration / Double(Self.steps)
            var posted: Int = 0
            for step in 1...Self.steps {
                // Ease-out (1 - (1-p)^2): fast start, decelerating tail.
                let p = Double(step) / Double(Self.steps)
                let eased = 1 - (1 - p) * (1 - p)
                let target = Int(Double(total) * eased)
                let delta = Int32(target - posted)
                posted = target

                let v: Int32
                let h: Int32
                switch dir {
                case .up:    v = delta;  h = 0
                case .down:  v = -delta; h = 0
                case .right: v = 0;      h = delta
                case .left:  v = 0;      h = -delta
                }

                if let event = CGEvent(scrollWheelEvent2Source: nil,
                                       units: .pixel,
                                       wheelCount: 2,
                                       wheel1: v,
                                       wheel2: h,
                                       wheel3: 0) {
                    event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                    event.post(tap: .cghidEventTap)
                }
                Thread.sleep(forTimeInterval: interval)
            }
        }
    }
}
