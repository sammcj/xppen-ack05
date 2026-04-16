import Foundation
import os

public final class ConfigStore {
    private let path: URL
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "ConfigStore")
    private var watchSource: DispatchSourceFileSystemObject?
    private var watchFD: Int32 = -1
    private var debounceWork: DispatchWorkItem?
    private let debounceInterval: TimeInterval = 0.25

    public init(path: URL) {
        self.path = path
    }

    deinit { stopWatching() }

    public static var defaultPath: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = appSupport.appendingPathComponent("ack05", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }

    public func load() throws -> Config {
        guard FileManager.default.fileExists(atPath: path.path) else {
            let fresh = DefaultConfig.make()
            try save(fresh)
            return fresh
        }
        let data = try Data(contentsOf: path)
        let decoder = JSONDecoder()
        do {
            return try decoder.decode(Config.self, from: data)
        } catch {
            let ts = Int(Date().timeIntervalSince1970)
            let backup = path.appendingPathExtension("corrupt-\(ts)")
            try? FileManager.default.moveItem(at: path, to: backup)
            log.error("config corrupt, backed up to \(backup.lastPathComponent, privacy: .public); reseeding defaults")
            let fresh = DefaultConfig.make()
            try save(fresh)
            return fresh
        }
    }

    public func save(_ config: Config) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: path, options: [.atomic])
    }

    /// Watch the config file for external edits and call `onChange` on every write.
    /// Re-arms itself if the file is replaced via `write(atomic:)` (which unlinks the
    /// original inode). Debounced by 250 ms so a burst of edits fires once.
    public func startWatching(onChange: @escaping (Config) -> Void) {
        stopWatching()

        let fd = open(path.path, O_EVTONLY)
        guard fd >= 0 else {
            log.error("watch open failed for \(self.path.path, privacy: .public)")
            return
        }
        watchFD = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename],
            queue: .main
        )
        source.setEventHandler { [weak self] in
            guard let self else { return }
            self.debounceWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.needsReopen() {
                    self.startWatching(onChange: onChange)  // re-arm on atomic replace
                }
                do {
                    let cfg = try self.load()
                    onChange(cfg)
                    self.log.info("config reloaded")
                } catch {
                    self.log.error("reload failed: \(error.localizedDescription, privacy: .public)")
                }
            }
            self.debounceWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + self.debounceInterval, execute: work)
        }
        source.setCancelHandler { [weak self] in
            guard let self else { return }
            if self.watchFD >= 0 { close(self.watchFD); self.watchFD = -1 }
        }
        source.resume()
        watchSource = source
    }

    public func stopWatching() {
        debounceWork?.cancel()
        debounceWork = nil
        watchSource?.cancel()
        watchSource = nil
    }

    private func needsReopen() -> Bool {
        // After atomic replace the original FD points at the unlinked inode.
        // If the path now resolves to a different inode, we must re-open.
        var st = stat()
        guard stat(path.path, &st) == 0, watchFD >= 0 else { return true }
        var currentFDStat = stat()
        if fstat(watchFD, &currentFDStat) != 0 { return true }
        return st.st_ino != currentFDStat.st_ino
    }
}
