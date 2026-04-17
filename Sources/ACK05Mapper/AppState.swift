import SwiftUI
import Foundation
import ACK05Core

/// Backs the menu-bar UI with live daemon state (via `StatusReader`) and the
/// current on-disk `Config` (via `ConfigStore`). Mutations flow through
/// `ConfigStore.save(...)`, which triggers the daemon's hot-reload watcher.
@MainActor
final class AppState: ObservableObject {
    @Published var status: StatusPayload?
    @Published var config: Config?
    @Published var daemonLive: Bool = false
    /// Most recently pressed button if it happened within `recentWindow`.
    /// Drives the "live press" highlight in the visual remote.
    @Published var recentlyPressed: ACK05Core.Button?

    private let recentWindow: TimeInterval = 0.5
    private let reader = StatusReader()
    private let store = ConfigStore(path: ConfigStore.defaultPath)
    private var livenessTimer: Timer?
    private var pressClearTimer: Timer?

    init() {
        // Initial load.
        config = try? store.load()
        if let initial = reader.loadOnce() {
            status = initial
            daemonLive = Self.isFresh(initial)
        }
        // Stream updates from the daemon's status file.
        reader.start { [weak self] payload in
            guard let self else { return }
            NSLog("ACK05Mapper: status update — lastPressedButton=\(String(describing: payload.lastPressedButton)) lastPressedAt=\(String(describing: payload.lastPressedAt))")
            Task { @MainActor in
                self.status = payload
                self.daemonLive = Self.isFresh(payload)
                self.refreshRecentlyPressed()
            }
        }
        // Reload config from disk whenever the daemon rewrites it.
        store.startWatching { [weak self] newConfig in
            Task { @MainActor in
                self?.config = newConfig
            }
        }
        // Separately poll liveness so "daemon quit" reflects within a second
        // even if status.json stops updating.
        livenessTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let s = self.status else { return }
                self.daemonLive = Self.isFresh(s)
            }
        }
    }

    var connected: Bool { daemonLive && (status?.connected ?? false) }

    func setActiveProfile(_ id: String) {
        guard var cfg = config else { return }
        cfg.activeProfileId = id
        save(cfg)
    }

    /// Writes `cfg` to disk; daemon's file watcher reloads automatically.
    func save(_ cfg: Config) {
        do {
            try store.save(cfg)
            config = cfg
        } catch {
            NSLog("ACK05Mapper: save failed: \(error)")
        }
    }

    /// A status heartbeat arrives every 1 s. If it's older than 4 s we treat
    /// the daemon as not running.
    private static func isFresh(_ s: StatusPayload) -> Bool {
        Date().timeIntervalSince(s.generatedAt) < 4.0
    }

    private func refreshRecentlyPressed() {
        guard let pressedAt = status?.lastPressedAt,
              let pressed = status?.lastPressedButton else {
            NSLog("ACK05Mapper: refreshRecentlyPressed — no lastPressed fields in payload")
            recentlyPressed = nil
            return
        }
        let age = Date().timeIntervalSince(pressedAt)
        NSLog("ACK05Mapper: refreshRecentlyPressed — pressed=\(pressed.rawValue) age=\(age)")
        guard age < recentWindow else {
            recentlyPressed = nil
            return
        }
        recentlyPressed = pressed
        // Schedule auto-clear so the highlight fades if no new press arrives.
        pressClearTimer?.invalidate()
        let remaining = recentWindow - age
        pressClearTimer = Timer.scheduledTimer(withTimeInterval: max(remaining, 0.05), repeats: false) { [weak self] _ in
            Task { @MainActor in self?.recentlyPressed = nil }
        }
    }
}
