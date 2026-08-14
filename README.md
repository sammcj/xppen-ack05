# xppen - XP-Pen ACK05 driver for macOS

A personal macOS driver for the **XP-Pen ACK05 Shortcut Remote** over USB cable, 2.4 GHz dongle or Bluetooth. Reads the device's shortcut keys + rotary dial and dispatches user-configured actions: keystrokes, shell commands, app launches, AppleScript, typed text, macOS system actions, and stepped or trackpad-style smooth scrolling.

Over USB it switches the device into its vendor bitmask mode, which reports all 11 buttons (including the dial click) as discrete bits and stops the firmware sending keystrokes at all. Over Bluetooth that mode is unavailable, so it falls back to decoding scancodes and swallowing them with a `CGEventTap`.

Ships as a headless LaunchAgent (`ack05d`) plus an optional menu-bar UI (`ACK05Mapper.app`) for live remapping.

```
    ╭───────────╮      ┌─────┐┌─────┐┌─────┐┌─────┐
   ╱  ┌───────┐  ╲     │ K1  ││ K2  ││ K3  ││     │
  │   │  K11  │   │    └─────┘└─────┘└─────┘│ K7  │
  │   └───────┘   │    ┌─────┐┌─────┐┌─────┐│     │
   ╲     dial     ╱    │ K4  ││ K5  ││ K6  ││     │
    ╰───────────╯      └─────┘└─────┘└─────┘└─────┘
    ↺           ↻      ┌─────┐┌────────────┐┌─────┐
                       │ K8  ││     K9     ││ K10 │
                       └─────┘└────────────┘└─────┘
```

- **K7** is tall, spanning the top two rows. **K9** is wide, spanning two columns.
- The bottom row runs the full width of the key block, so K10 sits under K7.
- **K11** is the click built into the dial. USB or dongle only, see Status below.
- **Dial** rotates both ways, bound to smooth scrolling by default.
- **K4/K5/K6** send bare modifiers (Shift/Ctrl/Alt) in the firmware's own layout, which is why they behave differently on the Bluetooth path.

---

## Status

Capability depends on transport, because the vendor bitmask collection is only published over USB.

|                             | USB cable / 2.4 GHz dongle | Bluetooth |
| --------------------------- | -------------------------- | --------- |
| Buttons                     | K1-K11                     | K1-K10    |
| Dial click (K11)            | yes                        | no        |
| Dial rotation               | yes                        | yes       |
| Keyboard layout independent | yes                        | no        |
| Needs keystroke suppression | no                         | yes       |

Transport is detected automatically and switches live, so unplugging the cable falls back to Bluetooth without restarting the daemon. The active path is shown in Preferences → Advanced.

Everything else is transport-independent: per-profile bindings, per-app profile overrides, menu-bar UI, hot config reload, smooth trackpad-style scrolling.

**Not supported:** any non-ACK05 device.

### Known issues

- **The live-press highlight does not fire.** The visual remote is supposed to glow the key you just pressed. The daemon writes it correctly (`status.json` carries `lastPressedButton` and a sub-second `lastPressedAt` on every press), so the fault is on the Mapper side. Cosmetic; everything else works.
- **Every daemon code change revokes its permissions.** The binary is ad-hoc signed, so its code hash changes on rebuild and macOS drops both grants. Re-toggle Input Monitoring and Accessibility after a daemon redeploy. Signing with a Developer ID certificate avoids this.

---

## Requirements

- macOS 14 (Sonoma) or newer (Apple Silicon or Intel).
- Xcode Command Line Tools (`xcode-select --install`) or a full Xcode install.
- An XP-Pen ACK05, connected by USB-C cable, its 2.4 GHz dongle, or paired over Bluetooth.

---

## Quick start

```bash
# from the repo root
bash scripts/deploy.sh
```

That will:
1. Run the test suite.
2. Build the daemon (`ack05d`) in release mode and install it as a user LaunchAgent (starts at login, restarts on crash).
3. Build `ACK05Mapper.app` and place it at `~/Applications/ACK05Mapper.app`, then launch it.

### Connecting the remote

**USB cable or 2.4 GHz dongle** - plug it in. Nothing else to do, and this is the mode that gives you all 11 buttons.

**Bluetooth** - hold **K11** (the dial click) for ~6 seconds until the LED blinks rapidly blue, then pair "Shortcut Remote" in System Settings → Bluetooth.

### Granting permissions

On first daemon run the system will prompt for:

- **Input Monitoring** - so IOHIDManager can read ACK05 reports. System Settings → Privacy & Security → Input Monitoring → add/toggle `~/Library/Application Support/ack05/ack05d`.
- **Accessibility** - so `CGEvent.post` can inject your chosen actions, and on Bluetooth so `CGEventTap` can swallow the device's default keystrokes. System Settings → Privacy & Security → Accessibility → same binary.

After granting either, macOS usually prompts to quit + reopen the process. `launchctl kickstart -k gui/$(id -u)/dev.sodae.ack05d` will restart the daemon cleanly.

### Add the menu bar to Login Items (optional)

System Settings → General → Login Items & Extensions → **+** → `~/Applications/ACK05Mapper.app`.

### Iteration

After editing any code:

```bash
bash scripts/deploy.sh           # rebuild both + redeploy
bash scripts/deploy.sh --daemon  # daemon only
bash scripts/deploy.sh --mapper  # mapper only
```

---

## Using the UI

**Menu bar icon** (dial glyph, green dot = connected):

- Profile picker - clicking switches `activeProfileId`, daemon hot-reloads.
- "Preferences..." / ⌘, - opens the Mapping window.
- "Reveal config in Finder" - opens `config.json`.

**Preferences → Mapping**

- **Visual remote layout** at the top: clicking any key selects it for editing. The layout matches the physical device, so K7 is the tall key and K9 the wide one. A pressed key is meant to glow briefly; see Known issues.
- **Profile picker** shows `(active)` on the currently-dispatching profile and a "Make Active" button when you're editing a non-active one.
- **Binding editor** (right pane): Action dropdown with 8 types:
  - **Keystroke** - live shortcut recorder; click, hold modifiers to see them live (⌃⌥⇧⌘), press a key to finalise. ESC cancels.
  - **Shell command** - runs via `/bin/sh -c`.
  - **Launch app** - pick an `.app` via NSOpenPanel, stores its bundle ID.
  - **AppleScript** - inline editor.
  - **Type text** - literal text, posted character-by-character as Unicode key events.
  - **System action** - Mission Control, Launchpad, Show Desktop, volume/brightness/mute, media transport.
  - **Scroll (stepped)** - classic line-by-line scroll-wheel event.
  - **Scroll (smooth, trackpad-style)** - ease-out pixel curve over ~180 ms per tick. Ticks stack for flick acceleration; a _single_ opposite-direction tick acts as a brake (stops, doesn't reverse); a second opposite tick commits the reversal.

**Preferences → App Overrides**

Rows of (bundle ID → profile). First match wins. The daemon watches the frontmost application via `NSWorkspace.didActivateApplicationNotification` and switches profile automatically.

**Preferences → Advanced**

Live daemon/remote status, the active transport, a profile-cycle-button picker, "Reveal config in Finder" and "Reset to defaults". Picking K11 as the cycle button only works on the USB and dongle paths.

---

## Default bindings

Out of the box, every button maps to an **F-key** so you can bind them from other tools (Hammerspoon, BetterTouchTool, apps with F-key shortcuts):

| Button   | Default action               |
| -------- | ---------------------------- |
| K1-K7    | `F14`..`F20` (via keystroke) |
| K8       | `Shift+F13`                  |
| K9       | `Shift+F14`                  |
| K10      | `Shift+F15`                  |
| K11      | `Shift+F16` (USB only)       |
| Dial CW  | Scroll up 3 lines            |
| Dial CCW | Scroll down 3 lines          |

> **Note:** `F14`-`F20` trigger _brightness/keyboard-backlight/media_ keys on some Macs (built-in MacBook keyboard, Magic Keyboard Touch ID). If you see brightness changing when pressing a remote key, rebind those buttons to something macOS never steals - a good "hyper key" pattern is `Ctrl+Alt+Shift+Cmd+A`, `Ctrl+Alt+Shift+Cmd+B`, etc. The shortcut recorder captures that in two clicks.

---

## Configuration

Stored at `~/Library/Application Support/ack05/config.json` as human-editable JSON. The daemon watches this file and hot-reloads within ~250 ms of any write, so you can edit it directly or let the UI handle writes.

Schema summary:

```json
{
  "version": 1,
  "activeProfileId": "default",
  "profileCycleButton": null,
  "appOverrides": [
    { "bundleId": "com.apple.Safari", "profileId": "web" }
  ],
  "profiles": [
    {
      "id": "default",
      "name": "Default",
      "bindings": {
        "b1":  { "type": "keystroke",    "keys": ["ctrl","alt","shift","cmd","a"] },
        "b7":  { "type": "shell",        "command": "say hello" },
        "b9":  { "type": "appLaunch",    "bundleId": "com.apple.Safari" },
        "b10": { "type": "applescript",  "source": "tell app \"Finder\" to activate" },
        "dialCW":  { "type": "smoothScroll", "direction": "up",   "pixels": 80 },
        "dialCCW": { "type": "smoothScroll", "direction": "down", "pixels": 80 }
      }
    }
  ]
}
```

Corrupt JSON gets renamed to `config.json.corrupt-<timestamp>` and defaults are reseeded on next read.

---

## Architecture

Two executables sharing one library.

```
                                ┌─────────────────────────────────┐
                                │ ~/Library/Application Support/  │
  ┌────────────────┐            │  ack05/                         │
  │  ack05d        │────reads──▶│    config.json  ◀─writes──┐     │
  │  LaunchAgent   │            │    status.json  ─reads─┐  │     │
  │                │────writes─▶│                        │  │     │
  │  - IOHIDManager│            └─────────────────────────┼──┼────┘
  │    on keyboard │                                      │  │
  │    collection  │                                      ▼  │
  │  - Parses 8B   │                              ┌──────────┴───────┐
  │    HID reports │                              │ ACK05Mapper.app  │
  │  - CGEventTap  │                              │  (SwiftUI)       │
  │    suppressor  │                              │  - MenuBarExtra  │
  │  - Dispatches  │                              │  - Settings      │
  │    actions     │                              │    window        │
  │  - AppWatcher  │                              │  - Live-press    │
  │  - Profile-    │                              │    indicator     │
  │    Resolver    │                              └──────────────────┘
  └────────────────┘
```

**Two input paths, chosen by transport.** `ACK05InputDevice` runs both and decides which one's events count.

_Vendor bitmask (USB cable or dongle)._ The ACK05 publishes a vendor HID collection on usage page `0xFF0A`, but only over USB. Sending it the packet `02 b0 04 00 00 00 00 00 00 00` - sniffed from XP-Pen's own driver by the Linux kymars project - switches it out of keyboard emulation into per-button bitmask reporting on report ID `0x02`:

```
02 f0 <k1..k8> <k9,k10,k11> .. .. .. <dial> ...
   ^^ 0xF0 = button frame, 0xF2 = battery/status
```

One bit per button, so no chord decoding and no ghosting, the dial click becomes visible, and the values are layout-invariant. Best of all the device stops emitting scancodes entirely, so nothing needs suppressing. The packet is re-sent on every attach, so replug and wake recover by themselves.

_Keyboard scancode (Bluetooth)._ The vendor collection is absent over BLE, so we match the keyboard collection, decode the 8-byte reports, and identify buttons by their (modifier, scancode) pairs. K11 is invisible here: the firmware reserves it for pairing and emits no distinguishable signature on short presses.

See `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md#12-m1-spike-results` for the original protocol investigation, and `docs/claude-analysis-2026-08-14.md` for the bitmask reverse-engineering session.

**Keystroke suppression (Bluetooth only).** On the scancode path macOS also delivers the ACK05's keystrokes to the focused app. A `CGEventTap` at `.cghidEventTap` / `.defaultTap` swallows any event matching what the HID reader just saw, within a 50 ms correlation window. Modifier-only buttons (K4/K5/K6) suppress `flagsChanged` events by matching the modifier's virtual keycode. Injected events carry a marker in `.eventSourceUserData` so a binding whose output overlaps its own trigger does not get eaten by our own tap.

**Live-press in the UI.** The daemon writes `status.json` including the most recent `lastPressedButton` + `lastPressedAt`. The Mapper polls that file every 100 ms while a window is open and every second otherwise (simpler than DispatchSource vnode watching, which proved unreliable to re-arm against atomic replaces).

---

## Development

```bash
swift build          # debug build, both targets
swift test           # 78 unit tests
swift run ack05d     # run daemon from source
swift run ACK05Mapper  # run menu-bar app from source
```

Source layout:

```
Sources/
├── ACK05Core/       # shared library, no UI
│   ├── Config/      # Config/Profile/Action types, ConfigStore, DefaultConfig
│   ├── Device/      # ACK05InputDevice picks a path:
│   │                #   VendorInputDevice + BitmaskReportParser   (USB)
│   │                #   KeyboardInputDevice + KeyboardReportParser
│   │                #     + KeystrokeSuppressor                   (Bluetooth)
│   ├── Dispatch/    # ActionDispatcher, ProfileResolver, AppWatcher
│   ├── Actions/     # Eight action executors + KeyCodeMap
│   └── IPC/         # StatusPayload, StatusWriter (daemon), StatusReader (UI)
├── ack05d/          # the daemon executable
└── ACK05Mapper/     # SwiftUI menu-bar app + preferences tabs
```

---

## Diagnostics

If something's off, these scripts help narrow it down:

| Script | Purpose |
| ------ | ------- |
| `scripts/check-permissions.swift` | Prints whether Input Monitoring / Accessibility are granted. |
| `scripts/spike-usb-bitmask.swift` | Baseline capture, mode switch, capture again, decode. Flags unexplained bits. Start here for protocol work. |
| `scripts/probe-k11-bitmask.swift` | Isolates K11 in bitmask mode, with K9 as a control. |
| `scripts/spike-ble-bitmask.swift` | Dumps the report descriptor and tests `SetReport`. Confirms it fails over BLE. |
| `scripts/probe-input-paths.swift` | Dumps HID reports and `CGEventTap` events side-by-side for 30 s. |
| `scripts/probe-k11.swift` | Matches all four HID collections and logs raw reports. |
| `scripts/probe-k11-nulls.swift` | Counts null reports to test the scancode-path K11 heuristic. |

Note that the bitmask scripts leave the device in bitmask mode until it is replugged.

Logs: `~/Library/Logs/ack05/ack05d.{out,err}.log` when running as a LaunchAgent, or stdout/stderr when running via `swift run`. Console.app filter: `subsystem:dev.sodae.ack05`.

---

## Limitations

- **K11 (dial click) needs USB.** The vendor bitmask collection is not published over Bluetooth, and on the scancode path K11 produces no distinguishable HID signature - the firmware reserves it for pairing (6 s long-press). Connect by cable or dongle to use it.
- **F21-F24 are not valid macOS virtual keycodes.** Apple's `HIToolbox/Events.h` only defines `kVK_F1`..`kVK_F20`. Binding a button to `"f21"` in `config.json` silently fails; use a modifier-qualified F-key like `shift+f14` instead.
- **Keyboard-layout caveat on the action side.** Both input paths are layout-invariant, but `KeystrokeAction` uses macOS virtual keycodes, which are not - "z" fires the physical key in the Z position, which may be Y on a German layout.
- **Bluetooth inherits the firmware's layout.** On the scancode path the device's own `Ctrl+Z` etc. are interpreted against your active keyboard layout, so on AZERTY the K8 undo arrives as `Ctrl+W`. The USB path is immune, since no scancodes are involved.
- **Mode switch is not persisted.** It is re-sent on every attach rather than stored on the device, so the remote reverts to keyboard emulation for anything else that uses it.
- **No `.app` code-signing.** Ad-hoc signed only. First launch needs right-click → Open to bypass Gatekeeper; subsequent launches work.

---

## Uninstall

```bash
bash scripts/uninstall-agent.sh
# Optionally also:
rm -rf ~/Applications/ACK05Mapper.app
rm -rf ~/Library/Application\ Support/ack05
rm -rf ~/Library/Logs/ack05
```

Config is preserved by `uninstall-agent.sh`; remove it manually if you want a clean slate.

---

## Docs index

- **Design spec** - `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md`
- **Plan A** (headless daemon) - `docs/superpowers/plans/2026-04-16-ack05-macos-driver-plan-a.md`
- **Plan B** (profiles + UI + polish) - `docs/superpowers/plans/2026-04-17-ack05-macos-driver-plan-b.md`
- **Bitmask reverse-engineering** - `docs/claude-analysis-2026-08-14.md`
- **Development log** - `docs/development-log.md`

---

## License

[PolyForm Noncommercial 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0) - do whatever you want with it for personal, hobby, research, or nonprofit use. Selling it or shipping it in a commercial product is not permitted. See `LICENSE`.
