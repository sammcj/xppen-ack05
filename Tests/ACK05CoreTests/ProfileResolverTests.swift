import XCTest
@testable import ACK05Core

final class ProfileResolverTests: XCTestCase {

    func makeConfig(active: String = "base",
                    overrides: [(String, String)] = [],
                    profiles: [String] = ["base"]) -> Config {
        let profs = profiles.map { id in
            Profile(id: id, name: id.capitalized, bindings: [:])
        }
        let ovs = overrides.map { AppOverride(bundleId: $0.0, profileId: $0.1) }
        return Config(version: 1,
                      activeProfileId: active,
                      profileCycleButton: nil,
                      appOverrides: ovs,
                      profiles: profs)
    }

    func test_baseProfile_whenNoOverrides() {
        let resolver = ProfileResolver(config: makeConfig())
        XCTAssertEqual(resolver.currentProfile()?.id, "base")
    }

    func test_appOverride_matchingBundle() {
        let cfg = makeConfig(overrides: [("com.apple.TextEdit", "ps")],
                             profiles: ["base", "ps"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setFrontmostBundle("com.apple.TextEdit")
        XCTAssertEqual(resolver.currentProfile()?.id, "ps")
    }

    func test_appOverride_nonMatchingBundle_fallsThroughToBase() {
        let cfg = makeConfig(overrides: [("com.apple.TextEdit", "ps")],
                             profiles: ["base", "ps"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setFrontmostBundle("com.apple.Safari")
        XCTAssertEqual(resolver.currentProfile()?.id, "base")
    }

    func test_manualOverride_winsOverAppOverride() {
        let cfg = makeConfig(overrides: [("com.apple.TextEdit", "ps")],
                             profiles: ["base", "ps", "custom"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setFrontmostBundle("com.apple.TextEdit")
        resolver.setManualOverride("custom")
        XCTAssertEqual(resolver.currentProfile()?.id, "custom")
    }

    func test_manualOverride_clearsWhenFrontmostBundleChanges() {
        let cfg = makeConfig(overrides: [("com.apple.TextEdit", "ps")],
                             profiles: ["base", "ps", "custom"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setFrontmostBundle("com.apple.Safari")
        resolver.setManualOverride("custom")
        XCTAssertEqual(resolver.currentProfile()?.id, "custom")
        resolver.setFrontmostBundle("com.apple.TextEdit")
        XCTAssertEqual(resolver.currentProfile()?.id, "ps")
    }

    func test_manualOverride_survivesSameBundleReactivation() {
        let cfg = makeConfig(profiles: ["base", "custom"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setFrontmostBundle("com.apple.Safari")
        resolver.setManualOverride("custom")
        resolver.setFrontmostBundle("com.apple.Safari") // same bundle
        XCTAssertEqual(resolver.currentProfile()?.id, "custom")
    }

    func test_manualOverride_unknownProfileId_fallsThrough() {
        let cfg = makeConfig(overrides: [("com.apple.TextEdit", "ps")],
                             profiles: ["base", "ps"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setFrontmostBundle("com.apple.TextEdit")
        resolver.setManualOverride("does-not-exist")
        XCTAssertEqual(resolver.currentProfile()?.id, "ps") // falls through to app override
    }

    func test_clearManualOverride_resumesAutoResolution() {
        let cfg = makeConfig(overrides: [("com.apple.TextEdit", "ps")],
                             profiles: ["base", "ps", "custom"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setFrontmostBundle("com.apple.TextEdit")
        resolver.setManualOverride("custom")
        XCTAssertEqual(resolver.currentProfile()?.id, "custom")
        resolver.clearManualOverride()
        XCTAssertEqual(resolver.currentProfile()?.id, "ps")
    }

    func test_reload_updatesConfigPreservesOverrideState() {
        var cfg = makeConfig(profiles: ["base", "custom"])
        let resolver = ProfileResolver(config: cfg)
        resolver.setManualOverride("custom")
        cfg.profiles.append(Profile(id: "new", name: "New", bindings: [:]))
        resolver.reload(config: cfg)
        XCTAssertEqual(resolver.currentProfile()?.id, "custom")
    }
}
