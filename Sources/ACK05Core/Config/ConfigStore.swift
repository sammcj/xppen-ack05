import Foundation
import os

public final class ConfigStore {
    private let path: URL
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "ConfigStore")

    public init(path: URL) {
        self.path = path
    }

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
}
