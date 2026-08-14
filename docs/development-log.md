# Development Log

A running chronological record of decisions, findings, pivots, and verified
behaviour. Updated as work progresses. Complements the spec (which captures
current intended behaviour) and the plans (which capture what to build).

## 2026-04-16

### Project start — research & brainstorming
Three parallel web-research agents gathered:
- ACK05 HID/BLE protocol references (kymars-xppen-ack05, David Revoy, libwacom)
- macOS user-space HID APIs (IOHIDManager, CGEvent, CGEventTap, TCC permissions)
- Existing mac solutions (all USB-only open-source; official XP-Pen driver has UX bugs)

Verdict: build from scratch, Swift + IOKit + SwiftUI, no kext/DriverKit.

### Design decisions (spec §1–§11)
- **Personal tool, not for distribution.** No notarization, Developer ID, or cloud sync.
- **Global profile + small number of per-app overrides.** Chosen over full per-app matching to keep UI simple.
- **All 7 action types** (keystroke, shell, app launch, AppleScript, text, system, scroll).
- **Profile switching via remote button + menu-bar dropdown.** Originally `dialClick` defaulted as cycle button.
- **Architecture:** daemon + SwiftUI menu-bar app, shared library, XPC between them.
- **Approach 1 (vendor bitmask mode) preferred, Approach 2 (CGEventTap) kept as fallback.** Approach 1 gated on Milestone 1 spike.

### Plan A written
- Covers M1+M2+M3 from the spec (spike + core input + actions).
- 11 bite-sized tasks with full Swift code + TDD steps.
- Pinned self-review checklist.

### Plan A execution
- Tasks 0–4 completed serially (bootstrap, ButtonEvent types, ReportParser, BitmaskMode).
- Tasks 6+7 dispatched in parallel (disjoint files) via subagent-driven-development.
- Tasks 5+8 dispatched in parallel (Device/ vs Actions/).
- Task 9 (ActionDispatcher) serial.
- Task 10 (daemon wiring) inline.
- 42 tests green at end of Plan A.

### Bugs caught during implementation
- Plan's `IOHIDReportCallback` closure had 6 params; C signature is 7 (added missing `IOHIDReportType`). Subagent flagged in `DONE_WITH_CONCERNS` on Task 5.
- `Button: CodingKeyRepresentable` needed for JSON-object encoding of `[Button: Action?]` dicts (Swift 5.6+ requirement).
- Duplicate F13/F14 key code in initial `KeyCodeMap`; corrected to kVK values from HIToolbox/Events.h.
- Removed `_Package.swift` scaffold and its `PlaceholderTests` at the end of Plan A.

## 2026-04-17

### M1 spike results — Approach 1 fails over BLE
Ran `scripts/spike-ble-bitmask.swift` against paired ACK05:
- Device enumerates as `Shortcut Remote`, transport `Bluetooth Low Energy`.
- Primary usage = Generic Desktop / Mouse (0x0001/0x0002).
- Report descriptor (286 bytes) exposes **no `0xFF0A` vendor collection** over BLE — only mouse + keyboard + digitizer.
- `IOHIDDeviceSetReport` with the magic packet returns `0xe00002f0` = `kIOReturnUnsupported` for both Output and Feature report types.

**Conclusion:** The ACK05 firmware exposes the vendor HID collection **only over USB**. The magic packet for bitmask mode is unreachable over Bluetooth.

### Pivot to Approach 2a (IOHIDManager on keyboard collection)
Second probe (`scripts/probe-input-paths.swift`) confirmed:
- `IOHIDManager` matched on the keyboard collection delivers 8-byte reports (Report ID 0x06) with modifier byte + scancodes.
- Reports carry **raw USB HID scancodes** (layout-invariant) — cleaner than CGEventTap's layout-interpreted virtual keycodes.
- CGEventTap **also** receives the same events (macOS dual-dispatches to HID + focused app).
- Decision: read via IOHIDManager, swallow duplicates via CGEventTap at `.cghidEventTap`/`.defaultTap` using a 50 ms correlation window.

### Button → scancode table established
Observed probe output + XP-Pen default keymap cross-referenced:

| Button | Modifier | Scancode | Meaning |
|---|---|---|---|
| K1 (b1) | 0x01 (Ctrl) | 0x12 (O) | Ctrl+O |
| K2 (b2) | 0x01 | 0x11 (N) | Ctrl+N |
| K3 (b3) | 0x00 | 0x3E (F5) | F5 |
| K4 (b4) | 0x02 (Shift) | 0x00 | Shift only |
| K5 (b5) | 0x01 | 0x00 | Ctrl only |
| K6 (b6) | 0x04 (Alt) | 0x00 | Alt only |
| K7 (b7) | 0x01 | 0x16 (S) | Ctrl+S |
| K8 (b8) | 0x01 | 0x1D (Z) | Ctrl+Z |
| K9 (b9) | 0x00 | 0x2C (Space) | Space |
| K10 (b10) | 0x03 | 0x1D | Ctrl+Shift+Z |
| Dial CW | 0x01 | 0x57 (KP+) | Ctrl+Keypad+ |
| Dial CCW | 0x01 | 0x56 (KP-) | Ctrl+Keypad- |
| K11 (dial click) | — | — | **No reliable HID signature** |

### Plan A pivot executed
- Deleted `HIDDevice`, `BitmaskMode`, `ReportParser` (bitmask-path only).
- Added `KeyboardReportParser` + 19 unit tests.
- Added `KeystrokeSuppressor` (`CGEventTap`, 50 ms correlation window).
- Added `KeyboardInputDevice` (`IOHIDManager` match on keyboard collection).
- `ack05d/main.swift` wired to new types. Build + 42 tests green.

### F21-F24 collide with keypad digits
Post-pivot physical test revealed `89<` typed into TextEdit for K8/K9/K10 actions. Root cause: `KeyCodeMap` guessed virtual keycodes `0x5B..0x5E` for F21–F24, but those map to `kVK_ANSI_Keypad8`, `kVK_ANSI_Keypad9`, and Czech-layout ISO `<`. **HIToolbox/Events.h defines virtual keycodes only for F1–F20.**

Fix:
- Removed `f21..f24` entries from `KeyCodeMap` (now return `nil`).
- Remapped default profile B8/B9/B10 to `shift+f13`, `shift+f14`, `shift+f15`.
- Test suite updated.

### Quick wins (Plan A refinements)

**Win A — K11 discovery:** ran `scripts/probe-k11.swift` matching all four candidate HID collections. K11 press emits two all-zero keyboard reports and nothing else — no mouse event, no digitizer event. Short presses are indistinguishable from idle state. Documented: K11 cannot be mapped as a software button over BLE. `profileCycleButton` default changed to `nil`.

**Win B — modifier-only suppression (K4/K5/K6):** HID modifier-only reports now trigger `markPendingModifier` entries matched by virtual keycode alone (flagsChanged events carry unreliable post-transition flags). Diff the HID modifier byte against the previous report to detect toggled bits. Verified: pressing K4 then typing `a` produced `a` (not `A`) in TextEdit.

**Win C — config hot-reload:** `ConfigStore.startWatching(onChange:)` installs a `DispatchSource.makeFileSystemObjectSource` on the config file, debounced 250 ms, re-arms on atomic-replace (inode mismatch check). `ack05d` reloads the dispatcher on change. Not yet physically verified by user.

## End of Plan A

18 commits on main, 43 tests passing, daemon works end-to-end over BLE.

Next: Plan B (M4 profiles + M5 UI + M6 polish). See
`docs/superpowers/plans/2026-04-17-ack05-macos-driver-plan-b.md`.

## Plan B-1 (M4) — ProfileResolver + AppWatcher

Added:
- `ProfileResolver`: precedence manual > app override > base. Manual override auto-clears when frontmost bundle changes. 9 unit tests.
- `AppWatcher`: wraps `NSWorkspace.didActivateApplicationNotification`. Fires `onChange(String?)` per activation. Notification-based, no polling.
- `ActionDispatcher` now takes `ProfileResolver` instead of raw `Config`. 2 new dispatcher tests for app override + manual override paths.
- `ack05d` creates resolver, AppWatcher, wires them; hot-reload continues to work through dispatcher.reload(config:) -> resolver.reload.

54 tests passing. Plan B-1 ready for physical verification.

**Physical test steps (user):**
1. Kill and restart daemon: `swift run ack05d`
2. Edit `~/Library/Application Support/ack05/config.json`: add under "profiles" a profile like `{"id":"textedit","name":"TextEdit","bindings":{"b1":{"type":"text","string":"hello from TextEdit"}}}` and under "appOverrides" add `{"bundleId":"com.apple.TextEdit","profileId":"textedit"}`. Save.
3. Console.app should log "dispatcher reloaded from hot config change".
4. Open TextEdit, press K1 — "hello from TextEdit" should type.
5. Switch to Safari, press K1 — the default F14 action fires (no-op in Safari).

## Plan B-2 IPC decision: file-based instead of XPC

Originally Plan B specified `NSXPCConnection` over a Mach service
(`dev.sodae.ack05.xpc`) for daemon ↔ UI communication. Reconsidered during
execution:

- Mach-service XPC requires either a LaunchAgent registration (tight coupling
  to M6/B3.1) or an anonymous listener handshake that doesn't survive app
  restarts gracefully.
- For a personal, single-user tool, file-based IPC is an order of magnitude
  simpler:
  - Daemon writes `~/Library/Application Support/ack05/status.json`
    periodically (and on state change).
  - UI reads `status.json` via the same `DispatchSource` file-watcher pattern
    already used for `config.json`.
  - UI writes config mutations to `config.json`; the daemon's existing
    `startWatching` hot-reloads them.
- Latency cost: one file-system round-trip (~ms). Imperceptible in a UI
  driven by human clicks.
- Failure mode: if the daemon crashes, `status.json` becomes stale. The UI
  can detect this with an mtime check and show a "daemon not running" state.

Plan B updated. Remaining Plan B-2 tasks become:
- `StatusPayload` + `StatusWriter` (daemon)
- `StatusReader` (UI)
- `ACK05Mapper.app` SwiftPM target + menu-bar shell
- Preferences window with Mapping / App Overrides / Advanced tabs
- First-run permission flow


## Plan B-2 progress: IPC layer + ACK05Mapper menu-bar app

### Daemon side
- `StatusPayload` (Codable snapshot of daemon state + profiles list)
- `StatusWriter`: writes status.json atomically; 1 s heartbeat so UI can
  detect a dead daemon by mtime.
- `ack05d/main.swift` updated: status written on startup, on every
  connection change, on every app change, on every config reload.

### UI side
- `StatusReader`: file-watcher on status.json; auto-reopens on atomic
  replace; also usable as one-shot `loadOnce()`.
- `ACK05Mapper` executable target (SwiftUI `MenuBarExtra`):
  - `ACK05MapperApp` sets `.accessory` activation policy so no Dock icon.
  - `AppState` ObservableObject watches status.json + config.json,
    exposes `connected`/`daemonLive`/`config`/`status`.
  - `MenuBarView`: connection status, frontmost-app caption, clickable
    profile list (sets `config.activeProfileId` and saves — daemon
    hot-reloads), "Reveal config in Finder", "Quit".

Build produces three executables: `ack05d`, `ACK05Mapper`, and the test
binary. 54 tests still passing. No UI tests (SwiftUI views verified
visually).

### Not yet in Plan B-2
- Preferences window (Mapping/App-Overrides/Advanced tabs).
- Record-a-keystroke UI.
- App picker for new overrides.
- First-run permission sheet.
- `.app` bundle packaging (currently `swift run ACK05Mapper` for dev).


## Plan B-2 complete: preferences window

Three-tab `Settings` scene added to `ACK05Mapper`:

- **Mapping tab** (`MappingTab.swift`): profile picker with New / Duplicate /
  Delete, button list in physical layout order, binding editor on the right
  via `BindingEditor.swift`.
- **Binding editor** (`BindingEditor.swift`): action-type picker that swaps
  form fields for the 7 action types. Record-keystroke captures via
  `NSEvent.addLocalMonitorForEvents`. App-bundle picker via `NSOpenPanel`
  filtered to `.applicationBundle`.
- **App overrides tab** (`AppOverridesTab.swift`): list + add (`NSOpenPanel`)
  + remove + profile picker per row.
- **Advanced tab** (`AdvancedTab.swift`): status readouts, profile-cycle-button
  picker (with explicit note that K11/dial-click is unreliable over BLE),
  "Reveal config in Finder", "Reset to defaults".

`SettingsLink` wired into MenuBarView for ⌘, shortcut.

One disambiguation needed: ACK05Core's `Button` enum collides with SwiftUI's
`Button` view in the Mapper module. Resolved by fully qualifying as
`ACK05Core.Button` where needed.



## 2026-08-14

### Vendor bitmask mode confirmed on hardware, and ported in

Full investigation record in `docs/claude-analysis-2026-08-14.md`. Summary of what changed here.

The device has a vendor HID collection on usage page `0xFF0A` that reports all eleven buttons as discrete bits. Sending it `02 b0 04 00 00 00 00 00 00 00` switches it out of keyboard emulation entirely. Confirmed working over USB-C and the 2.4 GHz dongle, not available over Bluetooth. This contradicts the design spec §2, which assumed the vendor collection was reachable over BLE; it is not, which is why the original spike failed and the driver ended up on the scancode path.

**K11 (dial click) is at byte 3, mask `0x04`.** Confirmed with `scripts/probe-k11-bitmask.swift` using K9 as a control. It had been declared unsupported since Plan A. `Button.dialClick` already existed in the enum and the UI already drew it; it had simply never received an event. It now has a default binding of `Shift+F16`.

An earlier prediction that K11 would emit `06 01 30` (`Ctrl+]`) on the scancode path was wrong. What it actually emits is a bare null report with no modifier and no scancode, which means the null-report heuristic used by junosuarez was the right mechanism after all. Not implemented, since bitmask mode makes it unnecessary.

### New device layer

- `Device/BitmaskReportParser.swift` — pure, edge-triggered, thirteen bits. Dial rotation emits `.pulse` with no release. Edge-triggering also absorbs the repeat frames K11 emits while held, which a per-frame dispatcher would double-fire on.
- `Device/VendorInputDevice.swift` — matches the vendor collection by usage page, sends the mode switch on **every attach** so replug and wake recover without intervention. A failed `SetReport` logs rather than throwing.
- `Device/ACK05InputDevice.swift` — runs both paths and gates keyboard events on `!vendorAttached`, so a machine with USB and Bluetooth both live does not double-fire. Throws only if neither path starts. Transport changes need no restart.

`KeystrokeSuppressor` and `InjectedEventMarker` were briefly slated for deletion (bitmask mode emits no scancodes, so there is nothing to suppress) and then kept, because the Bluetooth path still needs both.

19 new tests in `BitmaskReportParserTests.swift` from hardware-captured frames, plus 4 for the injection marker. Suite 55 → 78.

### Status IPC

`status.json` gained an optional `inputPath` so the UI can show the live transport. Optional so older files still decode.

**Bug found and fixed:** `StatusWriter.startHeartbeat` rebuilt the payload by hand and silently dropped every field added after it was written — `lastPressedButton`, `lastPressedAt`, and the new `inputPath`. One second after any update the UI lost them all. Replaced with `StatusPayload.refreshed(at:)` so adding a field cannot break the heartbeat again.

### UI

- **Settings window opened behind other windows.** `.accessory` apps are not brought forward by opening a window, and `SettingsLink` does not activate the app. Replaced with a button that calls `NSApp.activate()`, then `openSettings()`, then raises the settings window explicitly.
- **Keypad layout was wrong.** The bottom row (K8 / K9 / K10) is 242 pt wide but sat inside a 180 pt `VStack`, so it overflowed centred: K8 rendered left of K1 and K10 stopped short of K7. Restructured as a 4×3 block where the top two rows plus the tall K7 and the full-width bottom row both measure exactly `unit * 4 + gap * 3`.
- The centre divider between the button list and the binding editor was an `HSplitView` whose two `minWidth`s exceeded the window's, so the panes overlapped. Fixed pane widths, explicit `Divider`, window minimum raised to 760 × 560.
- Long captions overflowed the right edge; they now use a shared `caption(_:)` helper with `fixedSize(horizontal: false, vertical: true)`.
- K11 is no longer drawn as disabled, and the stale "not detectable over BLE" tooltip is gone.

### Resource use

- Removed an `NSLog` that fired on every status update, so once per second forever plus once per press.
- `StatusReader` now polls at 100 ms only while a window is on screen, and 1 s otherwise. The fast cadence exists for the live-press glow and bought nothing while idle. Timer leeway scales with the interval so the scheduler can coalesce the wakeups.
- `StatusReader`'s timer is now confined to its own queue rather than being written from main and read from the queue.

### Swift 6

`swift-tools-version` 5.9 → 6.0, all four targets on `swiftLanguageMode(.v6)`. Builds clean with zero warnings under complete strict concurrency.

- `SmoothScrollAction`'s four static mutable vars moved into a lock-guarded `State` class. The lock was already there; the state is now actually encapsulated behind it rather than being global mutable state that happened to be locked at each use site.
- `StatusReader`, `StatusWriter` and `AppWatcher` marked `@unchecked Sendable` with the confinement invariant documented on each.
- `AppleScriptAction.Error` carried an `NSDictionary`, which is not `Sendable`; it now carries the formatted description.
- `ack05d/main.swift` callbacks wrapped in `MainActor.assumeIsolated`. All of them genuinely arrive on the main runloop: `AppWatcher` and `ConfigStore` register on `.main`, and both HID readers schedule on `CFRunLoopGetMain()`.

### Docs

README rewritten for three transports, with the manual line wrapping removed throughout and a corrected keypad diagram. Investigation record added at `docs/claude-analysis-2026-08-14.md`.

### Settings window would not stay in front

Two separate causes that presented as one bug. The first fix (activate, then raise the window) addressed only half of it.

- **Opens behind other windows.** `.accessory` apps are not brought forward when a window opens.
- **Drops behind again on click-away.** The Settings scene's window is an `NSPanel`, which in an accessory app defaults to `hidesOnDeactivate`.

`SettingsWindow.present` now switches the app to `.regular` for as long as Preferences is open, sets `hidesOnDeactivate = false`, raises the window, and reverts to `.accessory` on `NSWindow.willCloseNotification`. A Dock icon appears while the window is open, which is the trade-off for a window that behaves like a normal one.

### Live-press highlight: still not firing

The visual remote has highlighted the pressed key since Plan B-2. It does not work on this machine, and chasing it turned up three genuine faults underneath, none of them in the feature itself.

`StatusWriter`'s heartbeat dropped `lastPressedButton` and `lastPressedAt` a second after every press. `JSONEncoder`'s `.iso8601` strategy truncates to whole seconds, so a fresh press could read as up to 1 s old against a 0.5 s freshness check. And underneath both, the daemon could not read the device at all: `swift build` leaves binaries **linker-signed** (`flags=0x20002`), which TCC refuses to hold an Input Monitoring grant against, so every `IOHIDDeviceOpen` was denied while the daemon still reported `connected: true`.

```
ack05d: (IOHIDLib) TCC deny IOHIDDeviceOpen
service=kTCCServiceListenEvent ... "result" => false
```

All three are fixed, and the daemon side is now demonstrably correct - `status.json` carries `lastPressedButton: b1` with a sub-second `lastPressedAt` on every press. The key still does not glow. Whatever remains is on the Mapper side, somewhere between `StatusReader` and the SwiftUI redraw, and is unexplained.

The feature is left in place as upstream had it rather than removed. If you are picking this up: the daemon's output is known good, so start at `AppState.refreshRecentlyPressed`.

The two silent ones survived because `StatusPayload` had no tests. Added `StatusPayloadTests`: date round-trip precision, the encoded timestamp actually carrying fractional seconds, backward-compatible decoding, and a whole-payload equality check on `refreshed(at:)` so a field added without updating it fails the suite. Verified by reverting each fix and watching the matching test fail. Suite 78 to 85.

Kept from the detour: `Permissions`, the daemon requesting Input Monitoring at startup, `inputMonitoring` and `accessibility` in `status.json`, and the Advanced tab readouts for both.

A second grant is needed and is easy to miss: without **Accessibility** the `CGEventTap` cannot be created, so on the Bluetooth path the device's own scancodes reach the focused app on top of whatever action fires. Binding K1 to type `echo hello` produced the text interleaved with `^O`, since K1's firmware `Ctrl+O` is `accept-line-and-down-history` in zsh and submitted the line mid-injection. That corrupts input rather than merely disabling a feature, so it is now reported in the UI rather than only logged.
