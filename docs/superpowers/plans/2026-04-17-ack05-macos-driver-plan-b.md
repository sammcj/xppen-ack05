# ACK05 macOS Driver — Plan B (M4 + M5 + M6)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax.

**Goal:** Add profiles + app-overrides (M4), a SwiftUI menu-bar + preferences UI (M5), and installer/polish (M6) on top of Plan A's headless daemon.

**Tech stack addition over Plan A:** SwiftUI (`MenuBarExtra`), AppKit (`NSWorkspace`, app-picker), XPC (`NSXPCConnection`), LaunchAgent plist.

**Spec reference:** `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md`

---

## Staged in three waves — commit at end of each

- **Plan B-1 (M4):** ProfileResolver + AppWatcher + dispatcher rewire (~5 tasks, no UI)
- **Plan B-2 (M5):** XPC protocol + menu-bar app + preferences tabs (~10 tasks)
- **Plan B-3 (M6):** LaunchAgent install, polish, README screenshots (~4 tasks)

Each wave produces shippable, testable software. Stop between waves if pacing/focus requires.

---

## Plan B-1 (M4) — profiles & app overrides

### Task B1.1: `ProfileResolver`

**Files:**
- Create: `Sources/ACK05Core/Dispatch/ProfileResolver.swift`
- Create: `Tests/ACK05CoreTests/ProfileResolverTests.swift`

Responsibility: given `Config` + frontmost bundle-ID + manual-override state, return the active `Profile`. Precedence (highest → lowest):
1. Manual override (if set and still valid)
2. First matching `appOverrides` entry by frontmost bundle-ID
3. `config.activeProfileId`

Manual override is set by calling `setManualOverride(profileId:)`. It auto-clears when the frontmost bundle-ID changes to a different bundle than the one active when the override was set.

TDD: 8 tests covering empty config, base profile, app-override match, app-override no-match, manual override, manual-override-clear-on-app-change, manual-override-survives-same-app, unknown-profileId-falls-through.

### Task B1.2: `AppWatcher`

**Files:**
- Create: `Sources/ACK05Core/Dispatch/AppWatcher.swift`

Wraps `NSWorkspace.shared.notificationCenter` `.didActivateApplicationNotification`. Exposes `var currentBundleID: String?` (published-style callback on change) and a closure `onChange: (String?) -> Void`. Starts polling immediately on `start()`. No unit tests (NSWorkspace is OS-integrated; integration-verified in daemon run).

### Task B1.3: Wire resolver into dispatcher

**Files:**
- Modify: `Sources/ACK05Core/Dispatch/ActionDispatcher.swift`

Replace the current `config.activeProfileId` lookup with `profileResolver.currentProfile()`. Dispatcher owns the resolver; resolver is fed by the daemon-level AppWatcher.

Add `setManualOverride(profileId:)` and `clearManualOverride()` pass-throughs.

Existing tests update: pass a `ProfileResolver` instead of raw `Config`. 4 existing dispatcher tests retained.

### Task B1.4: `ack05d` wires AppWatcher + manual override

**Files:**
- Modify: `Sources/ack05d/main.swift`

Add AppWatcher start, feeds resolver's `setFrontmostBundleID`. Config hot-reload path reloads the resolver too.

### Task B1.5: Physical verify B-1

Run `swift run ack05d`. Edit config to add an `appOverrides` entry for `com.apple.TextEdit → photoshop-like-profile`. Switch to TextEdit, press K1, should emit the overridden profile's action (not the default).

---

## Plan B-2 (M5) — UI

### Task B2.1: XPC protocol (`XPCProtocol.swift`)

`@objc public protocol ACK05XPCProtocol` with:
- `getStatus(reply: (StatusPayload) -> Void)`
- `setActiveProfile(id: String, reply: (Bool) -> Void)`
- `clearManualOverride(reply: () -> Void)`
- `reloadConfig(reply: () -> Void)`

`StatusPayload` is a `Codable` struct serialized over XPC as `Data`: active profile ID, list of profile names+IDs, connection state, last error string, frontmost bundle-ID. UI pulls status on a 1 s timer rather than push-streaming events (simpler, adequate for MVP).

### Task B2.2: XPC server

**Files:**
- Create: `Sources/ACK05Core/IPC/XPCServer.swift`
- Modify: `Sources/ack05d/main.swift` to start server

Mach service `dev.sodae.ack05.xpc`. Uses `NSXPCListener(machServiceName:)`. Exported interface delegates to dispatcher/resolver.

### Task B2.3: XPC client helper

**Files:**
- Create: `Sources/ACK05Core/IPC/XPCClient.swift`

UI side. Wraps `NSXPCConnection(machServiceName:)` with published current-status observable.

### Task B2.4: `ACK05Mapper` SwiftPM target

**Files:**
- Modify: `Package.swift` — add `.executableTarget(name: "ACK05Mapper", resources: [.process("Info.plist")])`
- Create: `Sources/ACK05Mapper/ACK05MapperApp.swift`
- Create: `Sources/ACK05Mapper/Info.plist` with `LSUIElement=YES`

`@main struct ACK05MapperApp: App` with `MenuBarExtra` and `Settings` scenes.

### Task B2.5: Menu-bar view

Menu items: profile list (radio-selectable), connection status line, "Open preferences…", "Quit".

### Task B2.6: Preferences tabs shell

Three-tab `TabView`: Mapping / App Overrides / Advanced. Skeleton only — detail views wired in subsequent tasks.

### Task B2.7: Mapping tab

Visual remote layout (re-uses the ASCII layout from spec §13 rendered as `Rectangle` buttons). Click a button → right-panel editor. Action-type dropdown swaps form per type. "Record keystroke" captures next keypress via local `NSEvent.addLocalMonitorForEvents`.

### Task B2.8: App overrides tab

List with add/remove, app-picker (uses `NSOpenPanel` filtered to `.app` bundles, extracts bundle ID via `Bundle(url:)`), reorder via drag.

### Task B2.9: Advanced tab

`profileCycleButton` dropdown, "Reveal config in Finder" button, "Reset to defaults" button (writes `DefaultConfig.make()` over config), connection status (read-only).

### Task B2.10: First-run permissions + save/reload glue

Permission probe on app launch → friendly sheet if anything missing. Save every mutation back through XPC (config hot-reload in daemon picks it up).

---

## Plan B-3 (M6) — polish

### Task B3.1: LaunchAgent plist + install script

**Files:**
- Create: `Resources/ack05d.plist`
- Create: `scripts/install-agent.sh`

Plist runs `ack05d` binary at login. Script copies plist to `~/Library/LaunchAgents/`, `launchctl bootstrap`, and verifies running.

### Task B3.2: README with screenshots + pairing guide

Replace current stub README with: pairing (hold K11 6 s), permission grants, install-agent instructions, troubleshooting.

### Task B3.3: Ad-hoc signing + entitlements

`codesign --sign -` both binaries with a plist that sets `com.apple.security.app-sandbox=false` and Hardened Runtime on.

### Task B3.4: Final physical verification

Reboot. Confirm: daemon starts, menu-bar app appears, press a button → action fires, edit config via UI → daemon reloads.

---

## Self-review checklist

- [ ] Config persists manual profile changes across daemon restart.
- [ ] App override wins over base profile when app matches.
- [ ] Menu-bar picker clicks immediately change active profile.
- [ ] Preferences window stays responsive with daemon restarts.
- [ ] All Plan A tests still pass.
- [ ] README reflects current pairing + permission + install steps.
