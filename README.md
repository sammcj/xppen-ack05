# xppen — XP-Pen ACK05 driver for macOS

A personal macOS driver for the **XP-Pen ACK05 Shortcut Remote** paired over
Bluetooth. Reads the device's 10 shortcut keys + rotary dial, swallows the
firmware's default keystrokes so they don't reach your apps, and dispatches
user-configured actions instead: keystrokes, shell commands, app launches,
AppleScript, typed text, macOS system actions, and stepped or trackpad-style
smooth scrolling.

Ships as a headless LaunchAgent (`ack05d`) plus an optional menu-bar UI
(`ACK05Mapper.app`) for live remapping.

```
            +-- right side --+
  ,-----.   [K1][K2][K3]|‾‾|      F14-ish actions you choose
 (  DIAL ) -[K4][K5][K6]|K7|      Modifier-only K4/K5/K6
  `--K11-'  [K8][  K9 ][K10]      Wide K9 / Tall K7
 ↺ CCW                             Smooth-scroll with trackpad feel
 ↻ CW
 · K11  = firmware-only (pairing)
```

---

## Status

- **Supported:** Bluetooth pairing, 10 mappable buttons (K1–K10), dial CW/CCW,
  per-profile bindings, per-app profile overrides, menu-bar UI, hot config
  reload, live-press indicator, smooth trackpad-style scrolling.
- **Not supported:** K11 (dial click) — the BLE firmware reserves it for
  pairing only and emits no distinguishable HID signature on short presses;
  2.4 GHz USB dongle / USB-C cable modes; any non-ACK05 device.

---

## Requirements

- macOS 14 (Sonoma) or newer (Apple Silicon or Intel).
- Xcode Command Line Tools (`xcode-select --install`) or a full Xcode install.
- An XP-Pen ACK05 paired to the Mac via Bluetooth.

---

## Quick start

```bash
# from the repo root
bash scripts/deploy.sh
```

That will:
1. Run the test suite.
2. Build the daemon (`ack05d`) in release mode and install it as a user
   LaunchAgent (starts at login, restarts on crash).
3. Build `ACK05Mapper.app` and place it at `~/Applications/ACK05Mapper.app`,
   then launch it.

### Pairing the remote

1. Hold **K11** (the dial click) on the remote for ~6 seconds until the LED
   blinks rapidly blue.
2. **System Settings → Bluetooth**, pair "Shortcut Remote".

### Granting permissions

On first daemon run the system will prompt for:

- **Input Monitoring** — so IOHIDManager can read ACK05 reports.
  System Settings → Privacy & Security → Input Monitoring →
  add/toggle `~/Library/Application Support/ack05/ack05d`.
- **Accessibility** — so `CGEventTap` can swallow the device's default
  keystrokes and `CGEvent.post` can inject your chosen actions.
  System Settings → Privacy & Security → Accessibility → same binary.

After granting either, macOS usually prompts to quit + reopen the process.
`launchctl kickstart -k gui/$(id -u)/dev.sodae.ack05d` will restart the
daemon cleanly.

### Add the menu bar to Login Items (optional)

System Settings → General → Login Items & Extensions → **+** →
`~/Applications/ACK05Mapper.app`.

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

- Profile picker — clicking switches `activeProfileId`, daemon hot-reloads.
- "Preferences…" / ⌘, — opens the Mapping window.
- "Reveal config in Finder" — opens `config.json`.

**Preferences → Mapping**

- **Visual remote layout** at the top: clicking any key selects it for
  editing, and the corresponding key *glows blue for ~500 ms when you press
  the physical button*, so you can identify which button is K1 vs K5 vs K7
  by just pressing them.
- **Profile picker** shows `(active)` on the currently-dispatching profile
  and a "Make Active" button when you're editing a non-active one.
- **Binding editor** (right pane): Action dropdown with 8 types:
  - **Keystroke** — live shortcut recorder; click, hold modifiers to see
    them live (⌃⌥⇧⌘), press a key to finalise. ESC cancels.
  - **Shell command** — runs via `/bin/sh -c`.
  - **Launch app** — pick an `.app` via NSOpenPanel, stores its bundle ID.
  - **AppleScript** — inline editor.
  - **Type text** — literal text, posted character-by-character as
    Unicode key events.
  - **System action** — Mission Control, Launchpad, Show Desktop,
    volume/brightness/mute, media transport.
  - **Scroll (stepped)** — classic line-by-line scroll-wheel event.
  - **Scroll (smooth, trackpad-style)** — ease-out pixel curve over
    ~180 ms per tick. Ticks stack for flick acceleration; a *single*
    opposite-direction tick acts as a brake (stops, doesn't reverse);
    a second opposite tick commits the reversal.

**Preferences → App Overrides**

Rows of (bundle ID → profile). First match wins. The daemon watches the
frontmost application via `NSWorkspace.didActivateApplicationNotification`
and switches profile automatically.

**Preferences → Advanced**

Live daemon/remote status, profile-cycle-button picker (note: K11 / dial
click isn't reliably detectable on BLE — see Limitations), "Reveal config in
Finder", "Reset to defaults".

---

## Default bindings

Out of the box, every button maps to an **F-key** so you can bind them from
other tools (Hammerspoon, BetterTouchTool, apps with F-key shortcuts):

| Button   | Default action                |
|----------|-------------------------------|
| K1–K7    | `F14`..`F20` (via keystroke)  |
| K8       | `Shift+F13`                   |
| K9       | `Shift+F14`                   |
| K10      | `Shift+F15`                   |
| Dial CW  | Scroll up 3 lines             |
| Dial CCW | Scroll down 3 lines           |
| K11      | (not bindable, see below)     |

> **Note:** `F14`–`F20` trigger *brightness/keyboard-backlight/media* keys
> on some Macs (built-in MacBook keyboard, Magic Keyboard Touch ID). If you
> see brightness changing when pressing a remote key, rebind those buttons
> to something macOS never steals — a good "hyper key" pattern is
> `Ctrl+Alt+Shift+Cmd+A`, `Ctrl+Alt+Shift+Cmd+B`, etc. The shortcut recorder
> captures that in two clicks.

---

## Configuration

Stored at `~/Library/Application Support/ack05/config.json` as
human-editable JSON. The daemon watches this file and hot-reloads within
~250 ms of any write, so you can edit it directly or let the UI handle
writes.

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

Corrupt JSON gets renamed to `config.json.corrupt-<timestamp>` and defaults
are reseeded on next read.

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
  │  • IOHIDManager│            └─────────────────────────┼──┼────┘
  │    on keyboard │                                      │  │
  │    collection  │                                      ▼  │
  │  • Parses 8B   │                              ┌──────────┴───────┐
  │    HID reports │                              │ ACK05Mapper.app  │
  │  • CGEventTap  │                              │  (SwiftUI)       │
  │    suppressor  │                              │  • MenuBarExtra  │
  │  • Dispatches  │                              │  • Settings      │
  │    actions     │                              │    window        │
  │  • AppWatcher  │                              │  • Live-press    │
  │  • Profile-    │                              │    indicator     │
  │    Resolver    │                              └──────────────────┘
  └────────────────┘
```

**Why IOHIDManager on the keyboard collection, not the vendor one?**
The ACK05's `0xFF0A` vendor HID collection (the clean bitmask protocol
documented by the Linux kymars driver) is **not exposed over Bluetooth** —
the firmware only publishes it on USB. Over BLE we only get the standard
Mouse / Keyboard / Digitizer collections. So we match on the keyboard
collection, decode the 8-byte reports, and use their (modifier, scancode)
pairs to identify which button was pressed. See
`docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md#12-m1-spike-results`
for the protocol investigation.

**Keystroke suppression.** macOS also delivers the ACK05's keystrokes to
the focused app. A `CGEventTap` at `.cghidEventTap` / `.defaultTap`
swallows any event that matches what the HID reader just saw, within a
50 ms correlation window. Modifier-only buttons (K4/K5/K6) suppress
`flagsChanged` events by matching the modifier's virtual keycode.

**Live-press in the UI.** The daemon writes `status.json` including the
most recent `lastPressedButton` + `lastPressedAt`. The Mapper polls that
file every 100 ms (simpler than DispatchSource vnode watching, plenty
fast for UI feedback).

---

## Development

```bash
swift build          # debug build, both targets
swift test           # 55 unit tests
swift run ack05d     # run daemon from source
swift run ACK05Mapper  # run menu-bar app from source
```

Source layout:

```
Sources/
├── ACK05Core/       # shared library, no UI
│   ├── Config/      # Config/Profile/Action types, ConfigStore, DefaultConfig
│   ├── Device/      # KeyboardInputDevice, KeyboardReportParser, KeystrokeSuppressor
│   ├── Dispatch/    # ActionDispatcher, ProfileResolver, AppWatcher
│   ├── Actions/     # Seven action executors + KeyCodeMap
│   └── IPC/         # StatusPayload, StatusWriter (daemon), StatusReader (UI)
├── ack05d/          # the daemon executable
└── ACK05Mapper/     # SwiftUI menu-bar app + preferences tabs
```

---

## Diagnostics

If something's off, these scripts help narrow it down:

| Script | Purpose |
|---|---|
| `scripts/check-permissions.swift` | Prints whether Input Monitoring / Accessibility are granted to the process's terminal. |
| `scripts/spike-ble-bitmask.swift` | Enumerates the ACK05 over IOHIDManager, dumps the report descriptor, tests whether `SetReport` works (it doesn't on BLE — kept for future USB work). |
| `scripts/probe-input-paths.swift` | Dumps every report received via `IOHIDManager` and every event caught by `CGEventTap`, side-by-side, for 30 s. Useful when reverse-engineering new firmware behaviour. |
| `scripts/probe-k11.swift` | Matches all four candidate HID collections and logs K11 presses. Retained in case a future firmware makes K11 mappable. |

Logs: `~/Library/Logs/ack05/ack05d.{out,err}.log` when running as a
LaunchAgent, or stdout/stderr when running via `swift run`. Console.app
filter: `subsystem:dev.sodae.ack05`.

---

## Limitations

- **K11 (dial click)** is unreliable over BLE. Short presses produce no
  distinguishable HID signature. Firmware uses long-press (6 s) for
  pairing. `profileCycleButton` defaults to `null`.
- **No USB support.** The vendor bitmask protocol would give cleaner
  per-bit button reads and a true dial click scancode, but USB
  enumeration on macOS lives in a different spot and isn't implemented
  yet. BLE-only for now.
- **F21–F24 are not valid macOS virtual keycodes.** Apple's
  `HIToolbox/Events.h` only defines `kVK_F1`..`kVK_F20`. Binding a
  button to `"f21"` in `config.json` silently fails; use a
  modifier-qualified F-key like `shift+f14` instead.
- **Keyboard-layout caveat:** because we read raw USB HID scancodes on
  the input side, the decoder is layout-invariant (works on QWERTY,
  AZERTY, Czech, etc.). But the *action* side (`KeystrokeAction`) uses
  macOS virtual keycodes, which ARE layout-dependent — "z" fires the
  physical key in the Z position, which may be Y on a German layout.
- **No `.app` code-signing.** Ad-hoc signed only. First launch needs
  right-click → Open to bypass Gatekeeper; subsequent launches work.

---

## Uninstall

```bash
bash scripts/uninstall-agent.sh
# Optionally also:
rm -rf ~/Applications/ACK05Mapper.app
rm -rf ~/Library/Application\ Support/ack05
rm -rf ~/Library/Logs/ack05
```

Config is preserved by `uninstall-agent.sh`; remove it manually if you
want a clean slate.

---

## Docs index

- **Design spec** — `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md`
- **Plan A** (headless daemon) — `docs/superpowers/plans/2026-04-16-ack05-macos-driver-plan-a.md`
- **Plan B** (profiles + UI + polish) — `docs/superpowers/plans/2026-04-17-ack05-macos-driver-plan-b.md`
- **Development log** — `docs/development-log.md`

---

## License

[PolyForm Noncommercial 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0) — do whatever you want with it for personal, hobby, research, or nonprofit use. Selling it or shipping it in a commercial product is not permitted. See `LICENSE`.
