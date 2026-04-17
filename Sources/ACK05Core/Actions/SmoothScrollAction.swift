import Foundation
import CoreGraphics

/// Posts a curve of pixel-unit continuous scroll-wheel events over ~180 ms so
/// the motion feels like an Apple trackpad's two-finger scroll.
///
/// Behaviour with a rotary input:
/// - Same direction as the currently-committed one → animate (stacks for flick).
/// - Opposite direction after a session: **first opposite tick is a brake**
///   that cancels any in-flight animation but does NOT animate itself. A
///   second opposite tick within 0.5 s commits the reversal and starts
///   animating that direction. This matches the user's intuition that a
///   single flick back should stop, not reverse.
/// - Idle for > 0.5 s resets state so the next tick animates immediately.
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
    private static let idleTimeout: TimeInterval = 0.5

    // Shared state for direction tracking + cancellation.
    private static let lock = NSLock()
    private static var committedDir: ScrollDirection?    // direction we're actively animating
    private static var pendingReverseDir: ScrollDirection?
    private static var lastTickAt: Date?
    private static var generation: Int = 0

    public func execute() throws {
        let dir = direction
        let total = max(pixels, 1)

        var shouldAnimate = false
        var myGeneration = 0

        Self.lock.lock()
        // Reset state if we've been idle long enough.
        if let last = Self.lastTickAt, Date().timeIntervalSince(last) > Self.idleTimeout {
            Self.committedDir = nil
            Self.pendingReverseDir = nil
            Self.generation &+= 1
        }
        Self.lastTickAt = Date()

        if Self.committedDir == nil {
            // Idle → start fresh in this direction.
            Self.committedDir = dir
            Self.pendingReverseDir = nil
            shouldAnimate = true
        } else if Self.committedDir == dir {
            // Continuing the committed direction.
            Self.pendingReverseDir = nil
            shouldAnimate = true
        } else if Self.pendingReverseDir == dir {
            // Second tick in the reversed direction → commit the reversal.
            Self.committedDir = dir
            Self.pendingReverseDir = nil
            Self.generation &+= 1  // cancel any lingering stale animation
            shouldAnimate = true
        } else {
            // First tick opposite to committed direction → brake only.
            Self.generation &+= 1       // cancel any in-flight committed animation
            Self.pendingReverseDir = dir
            shouldAnimate = false
        }
        myGeneration = Self.generation
        Self.lock.unlock()

        guard shouldAnimate else { return }

        Self.queue.async {
            let interval = Self.duration / Double(Self.steps)
            var posted: Int = 0
            for step in 1...Self.steps {
                // Bail if a reversal invalidated our generation.
                Self.lock.lock()
                let stillValid = Self.generation == myGeneration
                Self.lock.unlock()
                guard stillValid else { return }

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
