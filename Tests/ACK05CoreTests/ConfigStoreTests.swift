import XCTest
@testable import ACK05Core

final class ConfigStoreTests: XCTestCase {

    var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func test_load_missingFile_returnsDefaultAndWritesIt() throws {
        let store = ConfigStore(path: tempDir.appendingPathComponent("config.json"))
        let loaded = try store.load()
        XCTAssertEqual(loaded.activeProfileId, "default")
        XCTAssertTrue(FileManager.default.fileExists(atPath: tempDir.appendingPathComponent("config.json").path))
    }

    func test_load_validFile_roundTrips() throws {
        let store = ConfigStore(path: tempDir.appendingPathComponent("config.json"))
        var cfg = DefaultConfig.make()
        cfg.activeProfileId = "custom"
        cfg.profiles.append(Profile(id: "custom", name: "Custom", bindings: [.b1: .text(string: "hi")]))
        try store.save(cfg)
        let reloaded = try store.load()
        XCTAssertEqual(reloaded, cfg)
    }

    func test_load_corruptFile_renamesAndReseeds() throws {
        let path = tempDir.appendingPathComponent("config.json")
        try "not json".data(using: .utf8)!.write(to: path)
        let store = ConfigStore(path: path)
        let loaded = try store.load()
        XCTAssertEqual(loaded.activeProfileId, "default")
        let backups = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
            .filter { $0.hasPrefix("config.json.corrupt-") }
        XCTAssertEqual(backups.count, 1)
    }
}
