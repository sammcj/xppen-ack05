import Foundation

/// Computes the active `Profile` for an incoming `ButtonEvent` by combining
/// three sources of truth, in precedence order:
///
/// 1. **Manual override** — set by menu-bar click or remote cycle button.
/// 2. **App override** — first `config.appOverrides` entry whose `bundleId`
///    matches the current frontmost app.
/// 3. **Base** — `config.activeProfileId`.
///
/// Manual overrides auto-clear when the frontmost bundle changes to a
/// *different* bundle than the one active when the override was set. Staying
/// on the same app (or deactivation/reactivation of the same app) preserves it.
public final class ProfileResolver {
    private var config: Config
    private var frontmostBundleID: String?
    private var manualOverrideProfileID: String?
    private var bundleAtManualOverride: String?

    public init(config: Config) {
        self.config = config
    }

    public func reload(config: Config) {
        self.config = config
        // Validate manual override still refers to a real profile; clear if not.
        if let manual = manualOverrideProfileID,
           !config.profiles.contains(where: { $0.id == manual }) {
            manualOverrideProfileID = nil
            bundleAtManualOverride = nil
        }
    }

    public func setFrontmostBundle(_ bundleID: String?) {
        if let bundleAtManualOverride,
           bundleID != bundleAtManualOverride {
            manualOverrideProfileID = nil
            self.bundleAtManualOverride = nil
        }
        frontmostBundleID = bundleID
    }

    public func setManualOverride(_ profileID: String) {
        manualOverrideProfileID = profileID
        bundleAtManualOverride = frontmostBundleID
    }

    public func clearManualOverride() {
        manualOverrideProfileID = nil
        bundleAtManualOverride = nil
    }

    public var isManualOverrideActive: Bool { manualOverrideProfileID != nil }

    public func currentProfile() -> Profile? {
        // 1. Manual override (if it still points at a real profile)
        if let manual = manualOverrideProfileID,
           let profile = config.profiles.first(where: { $0.id == manual }) {
            return profile
        }
        // 2. App override
        if let bundle = frontmostBundleID,
           let match = config.appOverrides.first(where: { $0.bundleId == bundle }),
           let profile = config.profiles.first(where: { $0.id == match.profileId }) {
            return profile
        }
        // 3. Base
        return config.profiles.first(where: { $0.id == config.activeProfileId })
    }
}
