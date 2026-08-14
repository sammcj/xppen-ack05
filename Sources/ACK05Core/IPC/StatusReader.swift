import Foundation
import os

/// Reads `status.json` from the UI side. Polls every `pollInterval` seconds
/// and fires `onChange` when the decoded payload differs from the last one.
///
/// Polling (rather than DispatchSource file-watching) because the daemon
/// writes atomically (temp + rename) and that pattern fires events on the
/// original inode, which in practice proved unreliable to re-arm on macOS 14+.
/// `@unchecked Sendable`: every mutable field is touched only on `queue`.
public final class StatusReader: @unchecked Sendable {
    public typealias ChangeHandler = @Sendable (StatusPayload) -> Void

    private let path: URL
    private let pollInterval: TimeInterval
    private var activeInterval: TimeInterval
    private var timer: DispatchSourceTimer?
    private var lastPayload: StatusPayload?
    private let queue = DispatchQueue(label: "dev.sodae.ack05.statusreader")
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "StatusReader")

    public init(path: URL = StatusPath.defaultURL, pollInterval: TimeInterval = 0.1) {
        self.path = path
        self.pollInterval = pollInterval
        self.activeInterval = pollInterval
    }

    /// Direct, not via `stop()`: nothing else can hold a reference by now, and
    /// `queue.sync` from a deallocating object invites a deadlock.
    deinit { timer?.cancel() }

    public func loadOnce() -> StatusPayload? {
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        do {
            let data = try Data(contentsOf: path)
            let decoder = JSONDecoder()
            StatusDateCoding.configure(decoder)
            return try decoder.decode(StatusPayload.self, from: data)
        } catch {
            log.error("status read failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    public func start(onChange: @escaping ChangeHandler) {
        queue.async { [self] in
            timer?.cancel()
            let t = DispatchSource.makeTimerSource(queue: queue)
            t.schedule(deadline: .now(), repeating: activeInterval, leeway: leeway(for: activeInterval))
            t.setEventHandler { [weak self] in
                guard let self, let payload = self.loadOnce() else { return }
                guard payload != self.lastPayload else { return }
                self.lastPayload = payload
                DispatchQueue.main.async { onChange(payload) }
            }
            t.resume()
            timer = t
        }
    }

    /// The 100 ms cadence only buys anything while a window is on screen to
    /// show the live-press glow. Idle, it is ten file reads a second forever.
    public func setPolling(fast: Bool) {
        queue.async { [self] in
            let wanted = fast ? pollInterval : 1.0
            guard wanted != activeInterval else { return }
            activeInterval = wanted
            timer?.schedule(deadline: .now(), repeating: wanted, leeway: leeway(for: wanted))
        }
    }

    public func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
        }
    }

    /// Generous leeway lets the scheduler coalesce these wakeups with others.
    private func leeway(for interval: TimeInterval) -> DispatchTimeInterval {
        .milliseconds(Int(interval * 200))
    }
}
