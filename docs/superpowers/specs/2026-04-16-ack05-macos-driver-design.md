# ACK05 macOS Driver — Design Spec

**Date:** 2026-04-16
**Scope:** Personal-use macOS driver for the XP-Pen ACK05 Shortcut Remote, Bluetooth-paired variant, with a UI for remapping buttons and the dial.

## 1. Goals and non-goals

### Goals
- Read the ACK05's 10 buttons and rotary dial (CW, CCW, click) over a direct Bluetooth pairing (no 2.4GHz USB dongle, no USB cable).
- Let the user map each input to one of these action types: keystroke, shell command, app launch, AppleScript, typed text, macOS system action, scroll.
- Support a single global profile plus a small number of per-app overrides that auto-activate when a matching app is frontmost.
- Let the user cycle profiles manually via a dedicated button on the remote (default: dial click) AND via a menu-bar dropdown.
- Run as a headless LaunchAgent with an optional menu-bar UI. UI being closed must not stop input.
- Require no kext, no DriverKit extension, no root.

### Non-goals (out of scope for v1)
- Macros (timed multi-step sequences).
- Modifier-held states ("while B1 is held, dial = brush size").
- Multiple remotes simultaneously.
- iCloud or cross-device config sync.
- Community profile sharing, per-profile icons, custom theming.
- Developer ID signing, notarization, or distribution beyond the user's own machine.

## 2. Target device

- **Model:** XP-Pen ACK05 Shortcut Remote.
- **Connection in scope:** direct Bluetooth pairing (device advertises as `Shortcut Remote`; enter pairing by holding K11 for 6 seconds). 2.4GHz dongle and USB-C are out of scope.
- **USB VID/PID (also observed on BLE):** `0x28BD` / `0x0202`.
- **Vendor HID collection:** Usage Page `0xFF0A`, Usage `0x01`. The driver binds to this collection, not the keyboard collection.
- **Bitmask mode trigger:** feature/output report `02 B0 04 00 00 00 00 00 00 00`. After this, input reports become 32 bytes with Report ID `0xF0`.
- **Bitmask input layout** (source: kymars-xppen-ack05 Linux driver):

| Source | Input |
|---|---|
| `buf[2] & 0x01` | B1 |
| `buf[2] & 0x02` | B2 |
| `buf[2] & 0x04` | B3 |
| `buf[2] & 0x08` | B4 |
| `buf[2] & 0x10` | B5 |
| `buf[2] & 0x20` | B6 |
| `buf[2] & 0x40` | B7 |
| `buf[2] & 0x80` | B8 |
| `buf[3] & 0x01` | B9 |
| `buf[3] & 0x02` | B10 |
| `buf[7] & 0x01` | Dial CW (pulse) |
| `buf[7] & 0x02` | Dial CCW (pulse) |
| *unknown* | Dial click (must be reverse-engineered in M1) |

### Physical layout

```
 [B1] [B2] [B3]    ↻  dial CW
 [B4] [B5] [B6]    ↺  dial CCW
 [B7] [B8] [B9]    ·  dial click
 [B10]
```

## 3. Architecture

Two shipping components, one shared library, one persisted config file.

```
┌────────────────────────────────────┐      ┌──────────────────────┐
│  ack05d  (LaunchAgent, user scope) │──────│  Mapping JSON file   │
│  • IOHIDManager → matches VID/PID │      │  ~/Library/          │
│  • Binds Usage Page 0xFF0A,       │      │    Application       │
│    Usage 0x01 (vendor collection) │      │    Support/ack05/    │
│  • Sends bitmask magic packet     │      │    config.json       │
│  • Parses 32-byte reports         │      └──────────────────────┘
│  • Dispatches actions             │              ▲
│  • Watches frontmost app          │              │ read/write
│    (NSWorkspace notifications)    │              │
│  • Owns active-profile state      │      ┌──────────────────────┐
└────────────────────────────────────┘      │  ACK05Mapper.app     │
            │                   ▲           │  (SwiftUI menu-bar)  │
            ▼                   │  XPC      │  • Mapping editor    │
    CGEvent / NSWorkspace /     └──────────▶│  • Profile picker    │
    Process / NSAppleScript                 │  • Live-press view   │
                                            └──────────────────────┘
```

### Key choices
- **Daemon separate from UI.** UI can quit or crash without stopping input. Launch-on-login is one plist.
- **Swift end to end.** IOKit C APIs accessed via Swift interop.
- **IPC:** XPC over Mach service `dev.sodae.ack05.xpc`. UI ↔ daemon messages: `reloadConfig`, `setActiveProfile(id)`, `clearManualOverride`, `getStatus`, push-stream `buttonPressed(button, timestamp)`.
- **No DriverKit, no kext, no root.**

### Fallback (Approach 2)
If the BLE bitmask-mode probe in Milestone 1 fails, the same architecture stands. The daemon swaps `HIDDevice` (`IOHIDManager` on vendor collection) for `EventTapDevice` (`CGEventTap` filtered by device unique ID). All other components (config, dispatcher, UI, XPC) are unchanged. Known caveats of Approach 2: `CGEventTap` does not reliably receive external keyboard events on macOS 26+; dial click emits `Ctrl+$` by default; keyboard layout affects bound keys.

## 4. File layout

```
xppen/
├── Package.swift
├── Sources/
│   ├── ACK05Core/
│   │   ├── Config/
│   │   │   ├── Config.swift
│   │   │   ├── ConfigStore.swift
│   │   │   └── DefaultConfig.swift
│   │   ├── Device/
│   │   │   ├── HIDDevice.swift
│   │   │   ├── ReportParser.swift
│   │   │   ├── BitmaskMode.swift
│   │   │   └── EventTapDevice.swift      # Approach 2 fallback
│   │   ├── Dispatch/
│   │   │   ├── ActionDispatcher.swift
│   │   │   ├── ProfileResolver.swift
│   │   │   └── AppWatcher.swift
│   │   ├── Actions/
│   │   │   ├── Action.swift
│   │   │   ├── KeystrokeAction.swift
│   │   │   ├── ShellAction.swift
│   │   │   ├── AppLaunchAction.swift
│   │   │   ├── AppleScriptAction.swift
│   │   │   ├── TextAction.swift
│   │   │   ├── SystemAction.swift
│   │   │   └── ScrollAction.swift
│   │   └── IPC/
│   │       ├── XPCProtocol.swift
│   │       ├── XPCClient.swift
│   │       └── XPCServer.swift
│   ├── ack05d/
│   │   └── main.swift
│   └── ACK05Mapper/
│       ├── ACK05MapperApp.swift
│       ├── Views/
│       │   ├── MenuBarView.swift
│       │   ├── PreferencesView.swift
│       │   ├── MappingTab.swift
│       │   ├── AppOverridesTab.swift
│       │   ├── AdvancedTab.swift
│       │   ├── RemoteLayoutView.swift
│       │   ├── ActionPickerView.swift
│       │   └── LivePressIndicator.swift
│       └── State/
│           └── AppState.swift
├── Resources/
│   ├── ack05d.plist
│   ├── Info-Mapper.plist
│   └── Info-Daemon.plist
├── scripts/
│   ├── install-agent.sh
│   └── spike-ble-bitmask.swift
└── docs/
    └── superpowers/specs/
        └── 2026-04-16-ack05-macos-driver-design.md
```

**Boundary rules:**
- `ACK05Core` has zero UI and zero daemon-only dependencies.
- Only `Device/` imports IOKit. Everything else consumes `ButtonEvent` values.
- Each action type is one file in `Actions/`. Adding an action type never requires editing an existing action file.

## 5. Data model

### Config (JSON at `~/Library/Application Support/ack05/config.json`)

```json
{
  "version": 1,
  "activeProfileId": "default",
  "profileCycleButton": "dialClick",
  "appOverrides": [
    { "bundleId": "com.adobe.Photoshop",   "profileId": "photoshop" },
    { "bundleId": "com.apple.FinalCutPro", "profileId": "fcp" }
  ],
  "profiles": [
    {
      "id": "default",
      "name": "Default",
      "bindings": {
        "b1":  { "type": "keystroke", "keys": ["f14"] },
        "b2":  { "type": "keystroke", "keys": ["f15"] },
        "b3":  { "type": "keystroke", "keys": ["f16"] },
        "b4":  { "type": "keystroke", "keys": ["f17"] },
        "b5":  { "type": "keystroke", "keys": ["f18"] },
        "b6":  { "type": "keystroke", "keys": ["f19"] },
        "b7":  { "type": "keystroke", "keys": ["f20"] },
        "b8":  { "type": "keystroke", "keys": ["f21"] },
        "b9":  { "type": "keystroke", "keys": ["f22"] },
        "b10": { "type": "keystroke", "keys": ["f23"] },
        "dialCW":  { "type": "scroll", "direction": "up",   "amount": 3 },
        "dialCCW": { "type": "scroll", "direction": "down", "amount": 3 }
      }
    }
  ]
}
```

### Swift types

```swift
enum Button: String, Codable, CaseIterable {
    case b1, b2, b3, b4, b5, b6, b7, b8, b9, b10
    case dialCW, dialCCW, dialClick
}

enum Action: Codable {
    case keystroke(keys: [String])                        // ["cmd","shift","z"]
    case shell(command: String)                           // /bin/sh -c
    case appLaunch(bundleId: String)                      // NSWorkspace
    case applescript(source: String)                      // NSAppleScript
    case text(string: String)                             // typed via CGEvent
    case system(SystemAction)                             // .missionControl, .volumeUp, ...
    case scroll(direction: ScrollDirection, amount: Int)  // CGEvent scroll wheel, units = lines
}

enum SystemAction: String, Codable {
    case missionControl, showDesktop, launchpad
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown
    case playPause, nextTrack, previousTrack
}

enum ScrollDirection: String, Codable { case up, down, left, right }

struct AppOverride: Codable { let bundleId: String; let profileId: String }

struct Profile: Codable {
    let id: String
    var name: String
    var bindings: [Button: Action?]
}

struct Config: Codable {
    var version: Int
    var activeProfileId: String
    var profileCycleButton: Button?
    var appOverrides: [AppOverride]
    var profiles: [Profile]
}
```

### Semantics

- `profileCycleButton` names a physical button that cycles `profiles` in order when pressed. `dialClick` is the default. `bindings` never contains this button for that profile's duration; attempts to bind it in the UI are rejected.
- `appOverrides` is order-preserving. First matching `bundleId` wins when the frontmost app changes.
- Manual profile selection (menu bar or profile-cycle button) sets a "manual override" flag in daemon memory. Manual override suppresses app-override matching until either the user explicitly clears it (menu-bar "Clear override") or the frontmost app changes to a different bundle ID than the one that was frontmost when the override was set.
- `activeProfileId` persists to disk on change so restarts preserve the last manual selection.
- Keys in `keystroke` use friendly strings (`"cmd"`, `"shift"`, `"f14"`), mapped to `CGKeyCode` via a lookup table in `KeystrokeAction`.

### Default profile seed
B1…B10 → F14…F23 (10 keys; F24 unused). Dial CW → scroll up by 3 lines, Dial CCW → scroll down by 3 lines, Dial click → cycle profile.

## 6. UI

### Menu-bar (`MenuBarExtra`, always visible)
- Icon: dial glyph with status dot (🟢 connected, 🔴 disconnected, 🟡 missing permission / fallback mode).
- Dropdown: active profile marker, clickable list of profiles, connection status, last-press debug line, "Open preferences…", "Quit".

### Preferences window (`Settings` scene, three tabs)

**Tab 1 — Mapping:**
- Profile selector with New / Duplicate / Delete.
- Visual remote (10 buttons in physical layout + dial CW/CCW/click). Click a button to edit its binding in the right panel.
- Right panel: action-type dropdown swaps the form beneath it. Keystroke form has a "Record" button that captures a real key combo.
- Live-press indicator pulses the button the daemon just received, so the user can identify a physical button by pressing it.

**Tab 2 — App overrides:**
- Rows of (app picker → profile picker), reorderable.
- First match wins; order is priority.

**Tab 3 — Advanced:**
- Profile-cycle-button dropdown (all buttons + "none").
- Launch-at-login toggle (writes LaunchAgent plist).
- "Use fallback mode" toggle (Approach 2; grayed unless primary path has failed once on this machine).
- "Reveal config in Finder", "Reset to defaults".
- Read-only: connection state, last error, device transport (Bluetooth / USB).

### First-run flow
1. Welcome dialog explains permissions needed.
2. Sequentially triggers Input Monitoring, then Accessibility prompts with inline help text.
3. Waits for device to pair (instructions shown); polls `IOHIDManager` every 2 s.
4. On first connection, seeds default profile and opens Preferences.

### Visual style
Native macOS: `FormStyle.grouped`, `MenuBarExtra(.window)`, `LSUIElement = YES` (no Dock icon). Dark mode supported by SwiftUI defaults. No custom theming.

## 7. Permissions

| Permission | Used for | Triggered by |
|---|---|---|
| Input Monitoring | `IOHIDManagerOpen` on ACK05 | `IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)` on first daemon run |
| Accessibility | `CGEvent.post` for keystroke/scroll/text actions | `AXIsProcessTrustedWithOptions([prompt: true])` on first action |
| Automation (per target app) | AppleScript actions | First `NSAppleScript.executeAndReturnError` targeting that app |

Bluetooth permission is not requested; `IOHIDManager` does not require it for BLE-HID devices already paired through System Settings.

**Entitlements:** `com.apple.security.app-sandbox = false` (sandbox blocks raw HID). Hardened Runtime enabled. Ad-hoc signing acceptable for personal build; no Developer ID or notarization.

## 8. Error handling and edge cases

### Device
- **Not paired:** menu shows 🔴 with instructions. Daemon polls every 2 s.
- **Paired but disconnected (sleep):** daemon keeps device match registered; macOS reconnects automatically. Menu shows 🟡.
- **Bitmask-mode probe fails over BLE:** daemon logs `reason=bitmask_not_supported_over_ble`, auto-falls back to Approach 2, shows banner "Running in compatibility mode". User can also manually toggle the fallback.
- **Device lost mid-press:** actions are self-contained press-then-release sequences, so a disconnect mid-action cannot leave a stuck modifier on the host. Actions that haven't started yet are never dispatched after disconnect.
- **Edge-tracking recovery:** if a button-down bit in the device state stays set >5 s without any report delta, the daemon treats it as "released" for edge-tracking purposes, so the next real press fires the action instead of being suppressed as a hold-repeat. This handles the case where a release report is dropped by BLE.

### Actions
- Shell / AppleScript errors: stderr and error string captured and surfaced in a non-modal user notification referencing the button. No retry.
- App-launch errors: surfaced once per bundle-ID per daemon run.
- Unknown key name in config: action skipped, logged; no partial keystroke emitted.

### Config
- JSON parse error: rename existing file to `config.json.corrupt-<timestamp>`, seed defaults, surface in UI.
- Unknown `version`: run registered migration; if none, refuse to start and surface error.

### Concurrency
- One serial `DispatchQueue` for HID input. One concurrent queue for action execution, bounded at 16 in-flight (excess dropped + logged).
- XPC connection is advisory. Daemon keeps running without UI; UI shows 🔴 and offers "Restart daemon" (`launchctl kickstart`) if daemon is down.

### Logging
`os.Logger` with subsystem `dev.sodae.ack05`. File sink at `~/Library/Logs/ack05/daemon.log`. Retained 7 days, rotated daily.

## 9. Milestones

Each milestone is verifiable by a physical test. Milestone 1 is the gate on the whole architecture: if it fails, the project pivots to Approach 2 for all subsequent milestones without structural change.

### M1 — BLE bitmask spike
**Goal:** prove Approach 1 over Bluetooth.
- `scripts/spike-ble-bitmask.swift` run with `swift run`.
- Enumerate HID devices, match VID/PID, dump report descriptor and transport.
- Send magic packet via `IOHIDDeviceSetReport(.output)`.
- Log every input report (length, report ID, first 8 bytes).
- **Success:** after magic packet, 32-byte reports with Report ID `0xF0` arrive, and pressing B1 flips `buf[2] & 0x01`.
- **If fails over BLE:** M2+ use Approach 2; all other milestones unchanged.
- Also: reverse-engineer the dial-click byte/bit during this milestone.

### M2 — Core input pipeline
- SwiftPM skeleton, `ACK05Core` package.
- Real implementations of `HIDDevice`, `ReportParser`, `BitmaskMode`.
- `ButtonEvent` stream with press/release edge detection (diff current bits vs. previous).
- `ack05d` executable prints every `ButtonEvent` to stdout.
- **Verify:** running `swift run ack05d`, pressing every button and dial direction, seeing correct names.

### M3 — Action execution
- `Action` enum + all 7 cases implemented (keystroke, shell, appLaunch, applescript, text, system, scroll).
- `ActionDispatcher` wired to a hard-coded instance of the default profile from Section 5.
- `ConfigStore` loads and watches `config.json`.
- **Verify:** B1 types F14 into a text editor; dial scrolls Safari; B3 launches Safari.

### M4 — Profiles and app overrides
- `ProfileResolver` computes active profile from (manual override, app overrides, `activeProfileId`).
- `AppWatcher` subscribes to `NSWorkspace.didActivateApplicationNotification`.
- Dial-click cycles profiles when `profileCycleButton == "dialClick"`.
- **Verify:** dial click advances profile in the log; opening Photoshop auto-switches.

### M5 — UI
- `ACK05Mapper.app` with `MenuBarExtra`, Settings window, all three tabs, live-press visualizer, keystroke recorder.
- XPC protocol, server (in daemon), client (in UI).
- First-run permission flow.
- **Verify:** new macOS user profile installs the app, configures everything without touching JSON.

### M6 — Polish and install
- LaunchAgent plist, `install-agent.sh`, launch-at-login toggle.
- Logging coverage on all error paths in Section 8.
- Ad-hoc signing, Info.plist usage strings, README with pairing and permission screenshots.
- **Verify:** reboot, no terminals, press B1, everything works.

### Parallelization
Milestone 1 is strictly serial. After M1 and a brief pass defining shared types (`ButtonEvent`, `Action`, `Config`), three streams can proceed in parallel:
1. **M2 input pipeline** (`Device/` + daemon bootstrap).
2. **M3 action executors** (one file each, fully independent — 7 truly parallel tasks).
3. **M5 UI shell** (SwiftUI views + XPC protocol with mocked daemon data).

Integration happens when the three streams land. M4 is serial (depends on M2 and M3). M6 is serial (final polish). Expected wall-clock reduction on the parallelizable portion: ~40% overall, not 3×.

Execution uses the `superpowers:dispatching-parallel-agents` skill with strict file ownership: no agent edits files outside its stream.

## 10. Testing strategy

Personal use, not production. Emphasis on physical verification (real device) over exhaustive unit tests.

- **Unit tests (XCTest):** `ReportParser` (known 32-byte fixtures → expected `ButtonEvent`), `ProfileResolver` (override precedence), `ConfigStore` (round-trip, corruption recovery), `Action` Codable round-trip. No IOKit in unit tests.
- **Integration test (manual):** at the end of each milestone, run the physical test described above.
- **No UI tests.** SwiftUI previews + manual verification.

## 11. Open questions and known unknowns

- **BLE bitmask mode support.** Untested publicly. M1 resolves.
- **Dial-click byte/bit in bitmask mode.** Not in any public source. Reverse-engineered in M1.
- **Extra non-zero bytes in the 32-byte report** (offsets 4–6). May carry battery, connection, or dial-mode state. Investigate in M1, fold into `ReportParser` only if useful.
- **BLE reconnection reliability after macOS updates.** Community reports pairing loss after major macOS updates. Mitigation: clear documentation in README, no code change expected.
- **Stuck-bit timeout value** (currently 5 s). May need tuning based on real-world BLE dropout patterns.

## 12. M1 spike results (2026-04-16)

### What happened
Ran `scripts/spike-ble-bitmask.swift` against a paired ACK05 over Bluetooth.

**Device enumeration:**
- Product: `Shortcut Remote`
- Transport: `Bluetooth Low Energy`
- Primary usage page/usage: `0x0001 / 0x0002` (Generic Desktop / Mouse)
- Report descriptor (286 bytes) exposes exactly four top-level collections:
  - Mouse with Report ID `0x09` (pen-style pointer w/ pressure)
  - Mouse with Report ID `0x01`
  - Keyboard with Report ID `0x06` (standard 8-byte modifier + 6-scancode layout)
  - Digitizer/Pen with Report ID `0x07`
- **No `0xFF0A` vendor collection is present** over BLE.

**Bitmask-mode activation attempts:**
- `IOHIDDeviceSetReport(kIOHIDReportTypeOutput, reportID 0x02, MAGIC)` → `0xe00002f0` = `kIOReturnUnsupported`
- `IOHIDDeviceSetReport(kIOHIDReportTypeFeature, reportID 0x02, MAGIC)` → `0xe00002f0` = `kIOReturnUnsupported`

### Verdict
**Approach 1 (vendor bitmask mode) is unreachable over BLE.** The firmware only exposes vendor HID collection on USB. BLE endpoint rejects the magic packet at the HID layer.

### Pivot: adopt Approach 2
Input-layer architecture shifts from "read vendor bitmask reports" to "identify ACK05 keystrokes at the event layer and rewrite/swallow them." Two sub-variants pending one further data point:

- **2a (preferred):** Match `IOHIDManager` on the keyboard collection (`usagePage=0x01`, `usage=0x06`) and read Report ID `0x06` directly. Scancodes identify which button was pressed. Pair with a `CGEventTap` to swallow the corresponding `NSEvent.keyDown` so the focused app doesn't also receive it.
- **2b (fallback):** Pure `CGEventTap` at `.cgHIDEventTap` with `.tapOptionDefault`. Match events by the ACK05's specific keystroke patterns (Ctrl+Z, Ctrl+C, Ctrl+V, dial = Ctrl+/Ctrl-). Swallow by returning `nil`.

**Decision criterion:** whether `IOHIDManager` with a keyboard-collection match actually delivers input reports for a BLE HID keyboard on this macOS version. Resolved by a second spike run that includes button presses during the listen window.

### What this means for the rest of Plan A
- `ReportParser` (Task 3) — its 32-byte bitmask format is unused; delete.
- `BitmaskMode` (Task 4) — never called; delete.
- `HIDDevice` (Task 5) — wholesale replaced with `EventTapDevice` (or a keyboard-collection `IOHIDManager` in 2a).
- `Config` / `Actions` / `KeyCodeMap` / `ActionDispatcher` — unchanged.
- `ack05d` main — rewires the input producer to the new type; same dispatcher and executor stack below it.

### Additional permission
`CGEventTap` with `.tapOptionDefault` needs Accessibility. Already in the permission list; no new prompts.

### Known risk on macOS 26+
External (BLE) keyboards may bypass `CGEventTap` on newer macOS. If detected, fallback-of-fallback is a DriverKit HID driver — out of scope here, would require user to rethink the "no kext/DriverKit" constraint.

## 13. Physical layout + default keymap (resolved 2026-04-17)

### Physical layout (XP-Pen's official labels)
Dial on the left, 10 shortcut keys on the right.

```
            +--- right side ---+
  ,-----.   [ K1 ][ K2 ][ K3 ]|‾‾|
 (  DIAL ) -[ K4 ][ K5 ][ K6 ]|K7|   K7 spans two rows
  `--K11-'  [ K8 ][   K9   ][K10]   K9 is wide
            (K11 = roller push-switch at dial center)
```

Pairing trigger: long-press **K11** for 6 s.

### Internal naming (kept from original spec)
We keep `b1`..`b10` in code/config, mapped 1:1 to physical `K1`..`K10`. `dialClick` in code corresponds to XP-Pen's `K11`.

### Default BLE-keyboard scancode map (HID usage codes)
All default key events arrive as Report ID `0x06`, 8 bytes: `[0x06, modifiers, sc1, sc2, sc3, sc4, sc5, sc6]`. Modifier bits follow USB HID (`0x01` L-Ctrl, `0x02` L-Shift, `0x04` L-Alt, `0x08` L-GUI, upper 4 bits = right-hand variants).

| Button | Default meaning | Modifier | Scancode |
|---|---|---|---|
| K1 (b1)  | Ctrl+O            | 0x01 | 0x12 |
| K2 (b2)  | Ctrl+N            | 0x01 | 0x11 |
| K3 (b3)  | F5                | 0x00 | 0x3E |
| K4 (b4)  | Shift only        | 0x02 | 0x00 |
| K5 (b5)  | Ctrl only         | 0x01 | 0x00 |
| K6 (b6)  | Alt only          | 0x04 | 0x00 |
| K7 (b7)  | Ctrl+S            | 0x01 | 0x16 |
| K8 (b8)  | Ctrl+Z            | 0x01 | 0x1D |
| K9 (b9)  | Space             | 0x00 | 0x2C |
| K10 (b10)| Ctrl+Shift+Z      | 0x03 | 0x1D |
| Dial CW  | Ctrl+Keypad+      | 0x01 | 0x57 |
| Dial CCW | Ctrl+Keypad-      | 0x01 | 0x56 |
| K11 (dialClick) | unknown — test | ? | ? |

### Parsing rules
- **Edge tracking:** treat the (modifier, scancode) tuple as the "current identity." A press arrives when any new identity appears; a release arrives when the identity goes back to `(0, 0)`. Multi-press rollover means two scancodes can coexist; handle each independently.
- **Modifier-only buttons (K4/K5/K6):** emit as `(modifier, 0x00)`. These collide with the user physically holding Shift/Ctrl/Alt on their primary keyboard — but `IOHIDManager` matches by VID/PID, so from the *input reader's* perspective we only ever see the ACK05. Suppression is the place where this matters (below).
- **K10 vs K8:** both use scancode `0x1D` (Z); distinguished by modifier byte (0x01 vs 0x03).

### Suppression strategy (CGEventTap)
`IOHIDManager` gives us clean per-device reads. But macOS *also* delivers those same events to the focused app as keyboard input. To prevent the underlying Ctrl+S from firing while we map `K7` to `F17`, the daemon runs a `CGEventTap` at `.cgHIDEventTap` (`.tapOptionDefault`):

1. When an ACK05 scancode report arrives via `IOHIDManager`, record the (modifier-flags, keycode) pair with a 50 ms TTL in a small set.
2. The event tap callback checks whether an incoming keystroke matches any entry in the set. If yes → return `nil` (swallow) and remove the entry. If no → return the event unchanged.
3. Entries expire after 50 ms regardless, preventing stuck-swallow state from ghost IOHID reports.

Trade-off: if the user presses the same key combination on their real keyboard within 50 ms of an ACK05 press, it would also be swallowed. For a shortcut remote paired via BLE the physical cadence makes this very unlikely; we document it as a known edge case.

## 14. K11 (dial click) findings (2026-04-17)

Hunted K11 across all HID collections the ACK05 exposes over BLE. Probe script
`scripts/probe-k11.swift` matched four candidate (usagePage, usage) tuples:
Generic Desktop/Mouse, Generic Desktop/Keyboard, Digitizer/Pen, vendor `0xFF0A`.
macOS returned three `IOHIDDevice` handles, all presenting as
`usagePage=0x01 usage=0x02` — the BLE stack collapses the multi-collection
descriptor into a single logical surface over HID-over-GATT.

Pressing only K11 produced two all-zero keyboard reports
(`06 00 00 00 00 00 00 00`) and nothing else — no mouse event, no digitizer
event, no distinctive keyboard signature. An idle empty report is
indistinguishable from any legitimate "no keys pressed" update, so K11 cannot
be reliably detected as a software button on BLE.

**Impact:**
- `profileCycleButton` default changed from `.dialClick` to `nil`.
- K11 remains the hardware pairing trigger (6-second hold).
- Users who want remote-initiated profile cycling can bind any other
  (keystroke-emitting) button to it manually.
