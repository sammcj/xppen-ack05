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

    /// Direction tracking and animation cancellation, shared across every
    /// invocation. All access goes through the lock, hence `@unchecked`.
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var committedDir: ScrollDirection?
        private var pendingReverseDir: ScrollDirection?
        private var lastTickAt: Date?
        private var generation = 0

        /// Applies one dial tick. Returns whether to animate, and the
        /// generation that animation must keep matching to stay alive.
        func tick(_ dir: ScrollDirection, idleTimeout: TimeInterval) -> (animate: Bool, generation: Int) {
            lock.lock()
            defer { lock.unlock() }

            if let last = lastTickAt, Date().timeIntervalSince(last) > idleTimeout {
                committedDir = nil
                pendingReverseDir = nil
                generation &+= 1
            }
            lastTickAt = Date()

            let animate: Bool
            if committedDir == nil {
                committedDir = dir
                pendingReverseDir = nil
                animate = true
            } else if committedDir == dir {
                pendingReverseDir = nil
                animate = true
            } else if pendingReverseDir == dir {
                // Second tick in the reversed direction commits the reversal.
                committedDir = dir
                pendingReverseDir = nil
                generation &+= 1
                animate = true
            } else {
                // First tick opposite to the committed direction brakes only.
                generation &+= 1
                pendingReverseDir = dir
                animate = false
            }
            return (animate, generation)
        }

        func isCurrent(_ generation: Int) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return self.generation == generation
        }
    }

    private static let state = State()

    public func execute() throws {
        let dir = direction
        let total = max(pixels, 1)

        let (shouldAnimate, myGeneration) = Self.state.tick(dir, idleTimeout: Self.idleTimeout)
        guard shouldAnimate else { return }

        Self.queue.async {
            let interval = Self.duration / Double(Self.steps)
            var posted: Int = 0
            for step in 1...Self.steps {
                guard Self.state.isCurrent(myGeneration) else { return }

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
