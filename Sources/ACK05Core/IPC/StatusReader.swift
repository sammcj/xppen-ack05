import Foundation
import os

/// Reads `status.json` from the UI side. Polls every `pollInterval` seconds
/// and fires `onChange` when the decoded payload differs from the last one.
///
/// Polling (rather than DispatchSource file-watching) because the daemon
/// writes atomically (temp + rename) and that pattern fires events on the
/// original inode, which in practice proved unreliable to re-arm on macOS 14+.
/// At 100 ms cadence the latency is imperceptible for a UI live-press
/// indicator and re-reading a small JSON file is cheap.
public final class StatusReader {
    public typealias ChangeHandler = (StatusPayload) -> Void

    private let path: URL
    private let pollInterval: TimeInterval
    private var timer: DispatchSourceTimer?
    private var lastPayload: StatusPayload?
    private let queue = DispatchQueue(label: "dev.sodae.ack05.statusreader")
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "StatusReader")

    public init(path: URL = StatusPath.defaultURL, pollInterval: TimeInterval = 0.1) {
        self.path = path
        self.pollInterval = pollInterval
    }

    deinit { stop() }

    public func loadOnce() -> StatusPayload? {
        guard FileManager.default.fileExists(atPath: path.path) else { return nil }
        do {
            let data = try Data(contentsOf: path)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(StatusPayload.self, from: data)
        } catch {
            log.error("status read failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    public func start(onChange: @escaping ChangeHandler) {
        stop()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: pollInterval)
        t.setEventHandler { [weak self] in
            guard let self, let payload = self.loadOnce() else { return }
            if payload != self.lastPayload {
                self.lastPayload = payload
                DispatchQueue.main.async { onChange(payload) }
            }
        }
        t.resume()
        timer = t
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }
}
