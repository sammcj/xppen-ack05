import Foundation
import os

/// Reads and watches `status.json` from the UI side. Calls `onChange` whenever
/// the file is rewritten (daemon state change OR 1 s heartbeat); UI can detect
/// a stale/dead daemon by inspecting `generatedAt` age.
public final class StatusReader {
    public typealias ChangeHandler = (StatusPayload) -> Void

    private let path: URL
    private var watchFD: Int32 = -1
    private var source: DispatchSourceFileSystemObject?
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "StatusReader")

    public init(path: URL = StatusPath.defaultURL) {
        self.path = path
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
        let fd = open(path.path, O_EVTONLY)
        guard fd >= 0 else {
            // File may not exist yet — retry on a timer.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.start(onChange: onChange)
            }
            return
        }
        watchFD = fd
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename],
            queue: .main
        )
        src.setEventHandler { [weak self] in
            guard let self else { return }
            if self.needsReopen() {
                self.start(onChange: onChange)
            }
            if let payload = self.loadOnce() {
                onChange(payload)
            }
        }
        src.setCancelHandler { [weak self] in
            guard let self else { return }
            if self.watchFD >= 0 { close(self.watchFD); self.watchFD = -1 }
        }
        src.resume()
        self.source = src

        // Initial load so the UI has something to show immediately.
        if let payload = loadOnce() { onChange(payload) }
    }

    public func stop() {
        source?.cancel()
        source = nil
    }

    private func needsReopen() -> Bool {
        var st = stat()
        guard stat(path.path, &st) == 0, watchFD >= 0 else { return true }
        var cur = stat()
        if fstat(watchFD, &cur) != 0 { return true }
        return st.st_ino != cur.st_ino
    }
}
