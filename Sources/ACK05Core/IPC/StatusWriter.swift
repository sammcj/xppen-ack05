import Foundation
import os

/// Writes `StatusPayload` snapshots to `status.json` from the daemon side.
/// Caller invokes `update(with:)` on relevant state changes; a 1 s heartbeat
/// timer also re-writes so consumers can detect a stalled daemon by mtime.
public final class StatusWriter {
    private let path: URL
    private var current: StatusPayload?
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "dev.sodae.ack05.statuswriter")
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "StatusWriter")

    public init(path: URL = StatusPath.defaultURL) {
        self.path = path
    }

    public func update(with payload: StatusPayload) {
        queue.async { [weak self] in
            guard let self else { return }
            self.current = payload
            self.write(payload)
        }
    }

    public func startHeartbeat(interval: TimeInterval = 1.0) {
        queue.async { [weak self] in
            guard let self else { return }
            self.timer?.cancel()
            let t = DispatchSource.makeTimerSource(queue: self.queue)
            t.schedule(deadline: .now() + interval, repeating: interval)
            t.setEventHandler { [weak self] in
                guard let self, var p = self.current else { return }
                // Refresh timestamp so readers see liveness.
                p = StatusPayload(generatedAt: Date(),
                                  daemonPID: p.daemonPID,
                                  connected: p.connected,
                                  activeProfileID: p.activeProfileID,
                                  activeProfileName: p.activeProfileName,
                                  manualOverrideActive: p.manualOverrideActive,
                                  frontmostBundleID: p.frontmostBundleID,
                                  profiles: p.profiles,
                                  lastError: p.lastError)
                self.current = p
                self.write(p)
            }
            t.resume()
            self.timer = t
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.timer?.cancel()
            self?.timer = nil
        }
    }

    private func write(_ payload: StatusPayload) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(payload)
            try data.write(to: path, options: [.atomic])
        } catch {
            log.error("status write failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
