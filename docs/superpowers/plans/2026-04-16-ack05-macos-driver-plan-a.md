# ACK05 macOS Driver — Plan A (M1 + M2 + M3)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver a working headless `ack05d` daemon that reads the XP-Pen ACK05 over Bluetooth using vendor-collection bitmask mode, parses 32-byte reports into typed button/dial events, and dispatches 7 action types (keystroke, shell, appLaunch, applescript, text, system, scroll) based on a JSON config file. No UI, no profiles, no app-overrides yet — those are Plan B.

**Architecture:** One Swift package (`xppen`). Library target `ACK05Core` with Config/Device/Actions/Dispatch modules. Executable target `ack05d` that wires them together. BLE access via `IOHIDManager` bound to the vendor collection (Usage Page `0xFF0A`, Usage `0x01`). Actions posted via `CGEvent` / `NSWorkspace` / `Process` / `NSAppleScript`. TDD throughout: every parser, every action, every resolver has XCTest coverage with known-good fixtures. Manual physical verification at milestone boundaries.

**Tech Stack:** Swift 5.9+, SwiftPM, macOS 14+, IOKit/HID (C APIs via Swift interop), CoreGraphics, AppKit, XCTest.

**Spec reference:** `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md`

---

## Prerequisites

- macOS 14 (Sonoma) or newer.
- Xcode 15+ with Command Line Tools installed (`xcode-select -p` returns a path).
- The XP-Pen ACK05 paired over Bluetooth to the dev Mac (hold K11 for 6 s to enter pairing, then pair from System Settings → Bluetooth → "Shortcut Remote").
- Grant Input Monitoring to `/usr/bin/swift` and your Terminal during M1 (System Settings → Privacy & Security → Input Monitoring).

---

## File structure created by this plan

```
xppen/
├── Package.swift
├── scripts/
│   └── spike-ble-bitmask.swift
├── Sources/
│   ├── ACK05Core/
│   │   ├── Config/
│   │   │   ├── Config.swift
│   │   │   ├── ConfigStore.swift
│   │   │   └── DefaultConfig.swift
│   │   ├── Device/
│   │   │   ├── ButtonEvent.swift
│   │   │   ├── ReportParser.swift
│   │   │   ├── BitmaskMode.swift
│   │   │   └── HIDDevice.swift
│   │   ├── Actions/
│   │   │   ├── Action.swift
│   │   │   ├── ActionExecutor.swift
│   │   │   ├── KeyCodeMap.swift
│   │   │   ├── KeystrokeAction.swift
│   │   │   ├── ShellAction.swift
│   │   │   ├── AppLaunchAction.swift
│   │   │   ├── AppleScriptAction.swift
│   │   │   ├── TextAction.swift
│   │   │   ├── SystemAction.swift
│   │   │   └── ScrollAction.swift
│   │   └── Dispatch/
│   │       └── ActionDispatcher.swift
│   └── ack05d/
│       └── main.swift
└── Tests/
    └── ACK05CoreTests/
        ├── ReportParserTests.swift
        ├── ActionCodableTests.swift
        ├── KeyCodeMapTests.swift
        ├── ConfigStoreTests.swift
        └── ActionDispatcherTests.swift
```

---

## Task 0: Project bootstrap

**Files:**
- Create: `Package.swift`
- Create: `.gitignore`
- Create: `README.md`

- [ ] **Step 1: Initialize git**

Run: `cd /Users/sodae/projects/xppen && git init -b main`
Expected: `Initialized empty Git repository in /Users/sodae/projects/xppen/.git/`

- [ ] **Step 2: Write `.gitignore`**

```
.build/
.swiftpm/
*.xcodeproj/
DerivedData/
.DS_Store
```

- [ ] **Step 3: Write `Package.swift`**

```swift
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "xppen",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ack05d", targets: ["ack05d"]),
        .library(name: "ACK05Core", targets: ["ACK05Core"]),
    ],
    targets: [
        .target(
            name: "ACK05Core",
            path: "Sources/ACK05Core"
        ),
        .executableTarget(
            name: "ack05d",
            dependencies: ["ACK05Core"],
            path: "Sources/ack05d"
        ),
        .testTarget(
            name: "ACK05CoreTests",
            dependencies: ["ACK05Core"],
            path: "Tests/ACK05CoreTests"
        ),
    ]
)
```

- [ ] **Step 4: Write `README.md`**

```markdown
# xppen

Personal macOS driver for the XP-Pen ACK05 Shortcut Remote (Bluetooth).

See `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md` for design.
See `docs/superpowers/plans/` for implementation plans.

## Build
```
swift build
```

## Run
```
swift run ack05d
```
```

- [ ] **Step 5: Create directory skeleton**

Run:
```bash
mkdir -p Sources/ACK05Core/Config Sources/ACK05Core/Device Sources/ACK05Core/Actions Sources/ACK05Core/Dispatch Sources/ack05d Tests/ACK05CoreTests scripts
```

- [ ] **Step 6: Placeholder sources so SwiftPM resolves**

Create `Sources/ACK05Core/_Package.swift`:
```swift
// intentionally empty — placeholder so SwiftPM recognizes this as a non-empty target
public enum ACK05CoreVersion { public static let value = "0.1.0" }
```

Create `Sources/ack05d/main.swift`:
```swift
import ACK05Core

print("ack05d \(ACK05CoreVersion.value)")
```

- [ ] **Step 7: Verify build**

Run: `swift build`
Expected: `Build complete!` exit code 0.

- [ ] **Step 8: Verify run**

Run: `swift run ack05d`
Expected: prints `ack05d 0.1.0` and exits 0.

- [ ] **Step 9: Commit**

```bash
git add -A
git commit -m "chore: bootstrap Swift package skeleton"
```

---

## Task 1 (M1): BLE bitmask spike

**Goal:** Prove (or disprove) that the magic packet switches the ACK05 into 32-byte vendor bitmask mode over Bluetooth. This is the architectural gate.

**Files:**
- Create: `scripts/spike-ble-bitmask.swift`

- [ ] **Step 1: Write spike script**

Create `scripts/spike-ble-bitmask.swift`:

```swift
#!/usr/bin/env swift
// M1 spike: enumerate the ACK05, dump metadata, send the bitmask magic packet,
// observe subsequent input reports. Throw-away research code.
import Foundation
import IOKit
import IOKit.hid

let VID: Int32 = 0x28BD
let PID: Int32 = 0x0202
let MAGIC: [UInt8] = [0x02, 0xB0, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
let match: [String: Any] = [
    kIOHIDVendorIDKey as String: VID,
    kIOHIDProductIDKey as String: PID,
]
IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
    print("ERROR: IOHIDManagerOpen failed — grant Input Monitoring to Terminal and swift")
    exit(1)
}

guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !devices.isEmpty else {
    print("ERROR: no matching HID device — pair the ACK05 first (hold K11 for 6s)")
    exit(2)
}

for device in devices {
    let transport = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String) ?? "?"
    let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1
    let usage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int) ?? -1
    let product = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "?"
    print("device: product=\(product) transport=\(transport) usagePage=0x\(String(usagePage, radix: 16)) usage=0x\(String(usage, radix: 16))")

    if let desc = IOHIDDeviceGetProperty(device, kIOHIDReportDescriptorKey as CFString) as? Data {
        print("  report descriptor (\(desc.count) bytes): \(desc.map { String(format: "%02x", $0) }.joined(separator: " "))")
    }
}

// Install input-report callback on every matched device before sending the magic packet
var reportBufferBox: [ObjectIdentifier: UnsafeMutablePointer<UInt8>] = [:]
for device in devices {
    let bufferSize = 64
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    reportBufferBox[ObjectIdentifier(device)] = buffer
    IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, { _, _, _, reportID, report, length in
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        let hex = bytes.prefix(16).map { String(format: "%02x", $0) }.joined(separator: " ")
        print("report id=0x\(String(format: "%02x", reportID)) len=\(length) first16=\(hex)")
    }, nil)
}

// Send the magic packet as an Output report (report ID = 0x02)
for device in devices {
    let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1
    guard usagePage == 0xFF0A else { continue }
    let result = MAGIC.withUnsafeBufferPointer { ptr -> IOReturn in
        IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(MAGIC[0]), ptr.baseAddress!, MAGIC.count)
    }
    print("SetReport on vendor collection: \(result == kIOReturnSuccess ? "OK" : "FAILED (\(String(format: "0x%x", result)))")")
}

print("--- listening for 30 s — press every button, rotate + click the dial ---")
CFRunLoopRunInMode(.defaultMode, 30.0, false)
```

- [ ] **Step 2: Run the spike**

Run: `swift scripts/spike-ble-bitmask.swift`

Expected-on-success:
- Lists at least one device with `transport=Bluetooth` or `BluetoothLowEnergy`.
- After `SetReport on vendor collection: OK`, new reports appear with `id=0xf0 len=32` and bits in bytes 2/3/7 flipping as buttons/dial are used.

Expected-on-failure (any of):
- `SetReport … FAILED`: we cannot reach the vendor collection over BLE. Pivot to Approach 2 — notify user and re-plan.
- `SetReport OK` but only default keyboard-class reports continue: magic packet ignored over BLE. Pivot to Approach 2.
- `no matching HID device`: pairing issue, not an architecture problem. Re-pair, re-run.

- [ ] **Step 3: Record results**

Append the observed output to `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md` under a new `## 12. M1 spike results` section. Include: transport, usage page/usage, whether bitmask mode activated, which byte/bit fires on dial click (new info beyond Linux driver).

- [ ] **Step 4: Decision point (NO CODE CHANGE)**

- If bitmask mode activates over BLE: continue to Task 2.
- If not: STOP. Return to brainstorming to update the spec for Approach 2 (CGEventTap path). Plan A is then re-written with the CGEventTap input layer replacing Tasks 4 and 5.

- [ ] **Step 5: Commit**

```bash
git add scripts/spike-ble-bitmask.swift docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md
git commit -m "feat(spike): M1 BLE bitmask probe + observed results"
```

---

## Task 2: `Button` enum and `ButtonEvent` type

**Files:**
- Create: `Sources/ACK05Core/Device/ButtonEvent.swift`

- [ ] **Step 1: Write `ButtonEvent.swift`**

```swift
import Foundation

public enum Button: String, Codable, CaseIterable, Sendable, CodingKeyRepresentable {
    case b1, b2, b3, b4, b5, b6, b7, b8, b9, b10
    case dialCW, dialCCW, dialClick
}

public enum ButtonEventKind: Sendable {
    case pressed
    case released
    case pulse      // used for dialCW / dialCCW — stateless tick
}

public struct ButtonEvent: Sendable, Equatable {
    public let button: Button
    public let kind: ButtonEventKind
    public let timestamp: Date

    public init(button: Button, kind: ButtonEventKind, timestamp: Date = Date()) {
        self.button = button
        self.kind = kind
        self.timestamp = timestamp
    }
}

extension ButtonEventKind: Equatable {}
```

- [ ] **Step 2: Build**

Run: `swift build`
Expected: `Build complete!`

- [ ] **Step 3: Commit**

```bash
git add Sources/ACK05Core/Device/ButtonEvent.swift
git commit -m "feat(core): define Button and ButtonEvent types"
```

---

## Task 3: `ReportParser` (bitmask mode → ButtonEvent)

**Files:**
- Create: `Sources/ACK05Core/Device/ReportParser.swift`
- Create: `Tests/ACK05CoreTests/ReportParserTests.swift`

- [ ] **Step 1: Write failing test**

Create `Tests/ACK05CoreTests/ReportParserTests.swift`:

```swift
import XCTest
@testable import ACK05Core

final class ReportParserTests: XCTestCase {

    func makeFrame(id: UInt8 = 0xF0, b2: UInt8 = 0, b3: UInt8 = 0, b7: UInt8 = 0) -> [UInt8] {
        var frame = [UInt8](repeating: 0, count: 32)
        frame[0] = 0x00       // padding / report body
        frame[1] = id
        frame[2] = b2
        frame[3] = b3
        frame[7] = b7
        return frame
    }

    func test_noInput_noEvents() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame())
        XCTAssertEqual(events, [])
    }

    func test_b1_pressedOnce() {
        var parser = ReportParser()
        let frame = makeFrame(b2: 0x01)
        let events = parser.parse(reportID: 0xF0, bytes: frame)
        XCTAssertEqual(events.map(\.button), [.b1])
        XCTAssertEqual(events.map(\.kind), [.pressed])
    }

    func test_b1_pressedThenReleased() {
        var parser = ReportParser()
        _ = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x01))
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x00))
        XCTAssertEqual(events.map(\.button), [.b1])
        XCTAssertEqual(events.map(\.kind), [.released])
    }

    func test_b1_pressedTwice_emitsOnlyOnEdge() {
        var parser = ReportParser()
        _ = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x01))
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b2: 0x01))
        XCTAssertEqual(events, [])
    }

    func test_allTenButtons_bitMap() {
        var parser = ReportParser()
        let frame = makeFrame(b2: 0xFF, b3: 0x03)
        let events = parser.parse(reportID: 0xF0, bytes: frame)
        XCTAssertEqual(Set(events.map(\.button)),
                       Set([.b1, .b2, .b3, .b4, .b5, .b6, .b7, .b8, .b9, .b10]))
        XCTAssertTrue(events.allSatisfy { $0.kind == .pressed })
    }

    func test_dialCW_pulse() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b7: 0x01))
        XCTAssertEqual(events.map(\.button), [.dialCW])
        XCTAssertEqual(events.map(\.kind), [.pulse])
    }

    func test_dialCCW_pulse() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: makeFrame(b7: 0x02))
        XCTAssertEqual(events.map(\.button), [.dialCCW])
        XCTAssertEqual(events.map(\.kind), [.pulse])
    }

    func test_wrongReportID_ignored() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0x01, bytes: makeFrame(id: 0x01, b2: 0x01))
        XCTAssertEqual(events, [])
    }

    func test_shortFrame_ignored() {
        var parser = ReportParser()
        let events = parser.parse(reportID: 0xF0, bytes: [0x00, 0xF0, 0x01])
        XCTAssertEqual(events, [])
    }
}
```

- [ ] **Step 2: Run tests — confirm failure**

Run: `swift test --filter ReportParserTests`
Expected: compile error ("cannot find 'ReportParser' in scope"). That is the intended failing state.

- [ ] **Step 3: Implement `ReportParser`**

Create `Sources/ACK05Core/Device/ReportParser.swift`:

```swift
import Foundation

/// Parses 32-byte vendor-bitmask reports (ReportID 0xF0) from the ACK05.
///
/// The parser is stateful: it remembers the previous button bits so it can
/// emit edge-triggered `.pressed` / `.released` events. Dial CW/CCW are
/// emitted as `.pulse` because the device reports them as stateless ticks.
public struct ReportParser {
    public static let reportID: UInt8 = 0xF0
    public static let frameLength = 32

    private var previousButtonBits: UInt16 = 0

    public init() {}

    private static let bitOrder: [(Button, Int, Int)] = [
        (.b1,  2, 0x01),
        (.b2,  2, 0x02),
        (.b3,  2, 0x04),
        (.b4,  2, 0x08),
        (.b5,  2, 0x10),
        (.b6,  2, 0x20),
        (.b7,  2, 0x40),
        (.b8,  2, 0x80),
        (.b9,  3, 0x01),
        (.b10, 3, 0x02),
    ]

    public mutating func parse(reportID: UInt8, bytes: [UInt8]) -> [ButtonEvent] {
        guard reportID == Self.reportID else { return [] }
        guard bytes.count >= Self.frameLength else { return [] }

        let now = Date()
        var events: [ButtonEvent] = []

        var currentBits: UInt16 = 0
        for (index, (_, byte, mask)) in Self.bitOrder.enumerated() {
            if bytes[byte] & UInt8(mask) != 0 {
                currentBits |= UInt16(1 << index)
            }
        }

        let transitions = currentBits ^ previousButtonBits
        for (index, (button, _, _)) in Self.bitOrder.enumerated() {
            let mask = UInt16(1 << index)
            if transitions & mask != 0 {
                let pressed = currentBits & mask != 0
                events.append(ButtonEvent(button: button,
                                          kind: pressed ? .pressed : .released,
                                          timestamp: now))
            }
        }
        previousButtonBits = currentBits

        // Dial pulses (stateless)
        if bytes[7] & 0x01 != 0 {
            events.append(ButtonEvent(button: .dialCW, kind: .pulse, timestamp: now))
        }
        if bytes[7] & 0x02 != 0 {
            events.append(ButtonEvent(button: .dialCCW, kind: .pulse, timestamp: now))
        }

        return events
    }
}
```

- [ ] **Step 4: Run tests — confirm pass**

Run: `swift test --filter ReportParserTests`
Expected: `Test Suite 'ReportParserTests' passed`, 9 tests passed.

- [ ] **Step 5: Commit**

```bash
git add Sources/ACK05Core/Device/ReportParser.swift Tests/ACK05CoreTests/ReportParserTests.swift
git commit -m "feat(device): parse ACK05 bitmask reports into ButtonEvents"
```

**Note on `dialClick`:** The spec's Section 11 flags dial-click byte/bit as unknown. Once M1 determines where dial-click lives in the 32-byte frame, extend `ReportParser` with an additional test + branch. Until then, `dialClick` is not emitted by this parser.

---

## Task 4: `BitmaskMode` (magic-packet sender)

**Files:**
- Create: `Sources/ACK05Core/Device/BitmaskMode.swift`

- [ ] **Step 1: Implement `BitmaskMode`**

Create `Sources/ACK05Core/Device/BitmaskMode.swift`:

```swift
import Foundation
import IOKit
import IOKit.hid

/// Sends the vendor-specific "switch to bitmask mode" feature/output report
/// so the ACK05 stops emitting keyboard scancodes and starts emitting
/// 32-byte vendor reports (ReportID 0xF0) on its `0xFF0A` usage page.
public enum BitmaskMode {
    public static let packet: [UInt8] = [
        0x02, 0xB0, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    ]

    public enum ActivationError: Error, Equatable {
        case setReportFailed(IOReturn)
    }

    public static func activate(on device: IOHIDDevice) throws {
        let result = packet.withUnsafeBufferPointer { ptr -> IOReturn in
            IOHIDDeviceSetReport(device,
                                 kIOHIDReportTypeOutput,
                                 CFIndex(packet[0]),
                                 ptr.baseAddress!,
                                 packet.count)
        }
        guard result == kIOReturnSuccess else {
            throw ActivationError.setReportFailed(result)
        }
    }
}
```

- [ ] **Step 2: Build**

Run: `swift build`
Expected: `Build complete!`

- [ ] **Step 3: Commit**

```bash
git add Sources/ACK05Core/Device/BitmaskMode.swift
git commit -m "feat(device): add BitmaskMode.activate magic-packet sender"
```

---

## Task 5: `HIDDevice` (IOHIDManager wrapper)

**Files:**
- Create: `Sources/ACK05Core/Device/HIDDevice.swift`

- [ ] **Step 1: Implement `HIDDevice`**

Create `Sources/ACK05Core/Device/HIDDevice.swift`:

```swift
import Foundation
import IOKit
import IOKit.hid
import os

/// Opens the ACK05's vendor HID collection, activates bitmask mode,
/// and streams parsed `ButtonEvent`s to a caller-supplied handler.
///
/// Callers own the handler's thread safety. Events are delivered on the
/// main run loop where `IOHIDManager` is scheduled.
public final class HIDDevice {
    public static let vendorID: Int32 = 0x28BD
    public static let productID: Int32 = 0x0202
    public static let vendorUsagePage: Int32 = 0xFF0A
    public static let vendorUsage: Int32 = 0x01

    public typealias EventHandler = (ButtonEvent) -> Void
    public typealias ConnectionHandler = (Bool) -> Void

    private let manager: IOHIDManager
    private var parser = ReportParser()
    private var reportBuffer = [UInt8](repeating: 0, count: 64)
    private var openedDevices: Set<IOHIDDevice> = []
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "HIDDevice")

    public var onEvent: EventHandler?
    public var onConnectionChange: ConnectionHandler?

    public init() {
        self.manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    public enum StartError: Error {
        case managerOpenFailed(IOReturn)
    }

    public func start() throws {
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDDeviceUsagePageKey as String: Self.vendorUsagePage,
            kIOHIDDeviceUsageKey as String: Self.vendorUsage,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<HIDDevice>.fromOpaque(ctx).takeUnretainedValue()
            me.attach(device: device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<HIDDevice>.fromOpaque(ctx).takeUnretainedValue()
            me.detach(device: device)
        }, ctx)

        let openResult = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        guard openResult == kIOReturnSuccess else {
            throw StartError.managerOpenFailed(openResult)
        }
    }

    private func attach(device: IOHIDDevice) {
        guard !openedDevices.contains(device) else { return }
        openedDevices.insert(device)

        reportBuffer.withUnsafeMutableBufferPointer { buf in
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(device, buf.baseAddress!, buf.count, { ctx, _, _, _, reportID, report, length in
                guard let ctx else { return }
                let me = Unmanaged<HIDDevice>.fromOpaque(ctx).takeUnretainedValue()
                let bytes = Array(UnsafeBufferPointer(start: report, count: length))
                me.handleReport(id: UInt8(reportID), bytes: bytes)
            }, ctx)
        }

        do {
            try BitmaskMode.activate(on: device)
            log.info("bitmask mode activated")
        } catch {
            log.error("bitmask activation failed: \(String(describing: error), privacy: .public)")
        }

        onConnectionChange?(true)
    }

    private func detach(device: IOHIDDevice) {
        openedDevices.remove(device)
        if openedDevices.isEmpty {
            onConnectionChange?(false)
        }
    }

    private func handleReport(id: UInt8, bytes: [UInt8]) {
        let events = parser.parse(reportID: id, bytes: bytes)
        for event in events { onEvent?(event) }
    }
}
```

- [ ] **Step 2: Build**

Run: `swift build`
Expected: `Build complete!`

- [ ] **Step 3: Commit**

```bash
git add Sources/ACK05Core/Device/HIDDevice.swift
git commit -m "feat(device): IOHIDManager wrapper with auto-activation"
```

---

## Task 6: `Config` and `ConfigStore` (Codable + JSON persistence)

**Files:**
- Create: `Sources/ACK05Core/Config/Config.swift`
- Create: `Sources/ACK05Core/Config/DefaultConfig.swift`
- Create: `Sources/ACK05Core/Config/ConfigStore.swift`
- Create: `Tests/ACK05CoreTests/ConfigStoreTests.swift`

- [ ] **Step 1: Define `Config` types**

Create `Sources/ACK05Core/Config/Config.swift`:

```swift
import Foundation

public enum ScrollDirection: String, Codable, Sendable { case up, down, left, right }

public enum SystemActionKind: String, Codable, Sendable {
    case missionControl, showDesktop, launchpad
    case volumeUp, volumeDown, mute
    case brightnessUp, brightnessDown
    case playPause, nextTrack, previousTrack
}

public enum Action: Codable, Sendable, Equatable {
    case keystroke(keys: [String])
    case shell(command: String)
    case appLaunch(bundleId: String)
    case applescript(source: String)
    case text(string: String)
    case system(SystemActionKind)
    case scroll(direction: ScrollDirection, amount: Int)

    private enum CodingKeys: String, CodingKey {
        case type, keys, command, bundleId, source, string, action, direction, amount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        switch type {
        case "keystroke":   self = .keystroke(keys: try c.decode([String].self, forKey: .keys))
        case "shell":       self = .shell(command: try c.decode(String.self, forKey: .command))
        case "appLaunch":   self = .appLaunch(bundleId: try c.decode(String.self, forKey: .bundleId))
        case "applescript": self = .applescript(source: try c.decode(String.self, forKey: .source))
        case "text":        self = .text(string: try c.decode(String.self, forKey: .string))
        case "system":      self = .system(try c.decode(SystemActionKind.self, forKey: .action))
        case "scroll":      self = .scroll(direction: try c.decode(ScrollDirection.self, forKey: .direction),
                                            amount: try c.decode(Int.self, forKey: .amount))
        default:
            throw DecodingError.dataCorruptedError(forKey: .type, in: c,
                debugDescription: "unknown action type: \(type)")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .keystroke(let keys):
            try c.encode("keystroke", forKey: .type)
            try c.encode(keys, forKey: .keys)
        case .shell(let command):
            try c.encode("shell", forKey: .type)
            try c.encode(command, forKey: .command)
        case .appLaunch(let bundleId):
            try c.encode("appLaunch", forKey: .type)
            try c.encode(bundleId, forKey: .bundleId)
        case .applescript(let source):
            try c.encode("applescript", forKey: .type)
            try c.encode(source, forKey: .source)
        case .text(let string):
            try c.encode("text", forKey: .type)
            try c.encode(string, forKey: .string)
        case .system(let kind):
            try c.encode("system", forKey: .type)
            try c.encode(kind, forKey: .action)
        case .scroll(let dir, let amount):
            try c.encode("scroll", forKey: .type)
            try c.encode(dir, forKey: .direction)
            try c.encode(amount, forKey: .amount)
        }
    }
}

public struct AppOverride: Codable, Sendable, Equatable {
    public let bundleId: String
    public let profileId: String
    public init(bundleId: String, profileId: String) {
        self.bundleId = bundleId
        self.profileId = profileId
    }
}

public struct Profile: Codable, Sendable, Equatable {
    public let id: String
    public var name: String
    /// Nullable value means "unbound" — the button is present but does nothing.
    public var bindings: [Button: Action?]

    public init(id: String, name: String, bindings: [Button: Action?]) {
        self.id = id
        self.name = name
        self.bindings = bindings
    }
}

public struct Config: Codable, Sendable, Equatable {
    public var version: Int
    public var activeProfileId: String
    public var profileCycleButton: Button?
    public var appOverrides: [AppOverride]
    public var profiles: [Profile]

    public init(version: Int,
                activeProfileId: String,
                profileCycleButton: Button?,
                appOverrides: [AppOverride],
                profiles: [Profile]) {
        self.version = version
        self.activeProfileId = activeProfileId
        self.profileCycleButton = profileCycleButton
        self.appOverrides = appOverrides
        self.profiles = profiles
    }
}
```

- [ ] **Step 2: Write default config**

Create `Sources/ACK05Core/Config/DefaultConfig.swift`:

```swift
import Foundation

public enum DefaultConfig {
    public static func make() -> Config {
        let bindings: [Button: Action?] = [
            .b1:  .keystroke(keys: ["f14"]),
            .b2:  .keystroke(keys: ["f15"]),
            .b3:  .keystroke(keys: ["f16"]),
            .b4:  .keystroke(keys: ["f17"]),
            .b5:  .keystroke(keys: ["f18"]),
            .b6:  .keystroke(keys: ["f19"]),
            .b7:  .keystroke(keys: ["f20"]),
            .b8:  .keystroke(keys: ["f21"]),
            .b9:  .keystroke(keys: ["f22"]),
            .b10: .keystroke(keys: ["f23"]),
            .dialCW:  .scroll(direction: .up,   amount: 3),
            .dialCCW: .scroll(direction: .down, amount: 3),
        ]
        let defaultProfile = Profile(id: "default", name: "Default", bindings: bindings)
        return Config(version: 1,
                      activeProfileId: "default",
                      profileCycleButton: .dialClick,
                      appOverrides: [],
                      profiles: [defaultProfile])
    }
}
```

- [ ] **Step 3: Write failing tests**

Create `Tests/ACK05CoreTests/ConfigStoreTests.swift`:

```swift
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
```

- [ ] **Step 4: Run — confirm failure**

Run: `swift test --filter ConfigStoreTests`
Expected: compile error ("cannot find 'ConfigStore' in scope").

- [ ] **Step 5: Implement `ConfigStore`**

Create `Sources/ACK05Core/Config/ConfigStore.swift`:

```swift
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
```

- [ ] **Step 6: Run — confirm pass**

Run: `swift test --filter ConfigStoreTests`
Expected: 3 tests passed.

- [ ] **Step 7: Action Codable round-trip test**

Create `Tests/ACK05CoreTests/ActionCodableTests.swift`:

```swift
import XCTest
@testable import ACK05Core

final class ActionCodableTests: XCTestCase {

    func roundTrip(_ action: Action) throws -> Action {
        let data = try JSONEncoder().encode(action)
        return try JSONDecoder().decode(Action.self, from: data)
    }

    func test_keystroke() throws {
        XCTAssertEqual(try roundTrip(.keystroke(keys: ["cmd", "z"])), .keystroke(keys: ["cmd", "z"]))
    }
    func test_shell() throws {
        XCTAssertEqual(try roundTrip(.shell(command: "say hi")), .shell(command: "say hi"))
    }
    func test_appLaunch() throws {
        XCTAssertEqual(try roundTrip(.appLaunch(bundleId: "com.apple.Safari")),
                       .appLaunch(bundleId: "com.apple.Safari"))
    }
    func test_applescript() throws {
        XCTAssertEqual(try roundTrip(.applescript(source: "tell application \"Finder\" to activate")),
                       .applescript(source: "tell application \"Finder\" to activate"))
    }
    func test_text() throws {
        XCTAssertEqual(try roundTrip(.text(string: "hello")), .text(string: "hello"))
    }
    func test_system() throws {
        XCTAssertEqual(try roundTrip(.system(.missionControl)), .system(.missionControl))
    }
    func test_scroll() throws {
        XCTAssertEqual(try roundTrip(.scroll(direction: .up, amount: 3)),
                       .scroll(direction: .up, amount: 3))
    }
    func test_unknownType_rejects() {
        let bad = #"{"type":"telepathy","subject":"user"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try JSONDecoder().decode(Action.self, from: bad))
    }
}
```

- [ ] **Step 8: Run all tests**

Run: `swift test`
Expected: all tests passed.

- [ ] **Step 9: Commit**

```bash
git add Sources/ACK05Core/Config Tests/ACK05CoreTests/ConfigStoreTests.swift Tests/ACK05CoreTests/ActionCodableTests.swift
git commit -m "feat(config): Config/Profile/Action types + JSON store"
```

---

## Task 7: `KeyCodeMap` (friendly key name → `CGKeyCode`)

**Files:**
- Create: `Sources/ACK05Core/Actions/KeyCodeMap.swift`
- Create: `Tests/ACK05CoreTests/KeyCodeMapTests.swift`

- [ ] **Step 1: Write failing tests**

Create `Tests/ACK05CoreTests/KeyCodeMapTests.swift`:

```swift
import XCTest
import CoreGraphics
@testable import ACK05Core

final class KeyCodeMapTests: XCTestCase {
    func test_letter() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "a"), 0x00)
    }
    func test_letterCaseInsensitive() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "Z"), 0x06)
    }
    func test_modifier_cmd() {
        XCTAssertNotNil(KeyCodeMap.modifierFlag(for: "cmd"))
    }
    func test_modifier_command_alias() {
        XCTAssertEqual(KeyCodeMap.modifierFlag(for: "command"), KeyCodeMap.modifierFlag(for: "cmd"))
    }
    func test_functionKey_f14() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "f14"), 0x6B)
    }
    func test_functionKey_f23() {
        XCTAssertEqual(KeyCodeMap.keyCode(for: "f23"), 0x5D)
    }
    func test_unknown_nil() {
        XCTAssertNil(KeyCodeMap.keyCode(for: "blorp"))
    }
    func test_partition_keysAndModifiers() {
        let parts = KeyCodeMap.partition(["cmd", "shift", "z"])
        XCTAssertEqual(parts.modifiers.count, 2)
        XCTAssertEqual(parts.keys, [0x06])
    }
}
```

- [ ] **Step 2: Run — confirm failure**

Run: `swift test --filter KeyCodeMapTests`
Expected: compile error.

- [ ] **Step 3: Implement `KeyCodeMap`**

Create `Sources/ACK05Core/Actions/KeyCodeMap.swift`:

```swift
import Foundation
import CoreGraphics

public enum KeyCodeMap {
    public struct Partition {
        public var modifiers: [CGEventFlags]
        public var keys: [CGKeyCode]
    }

    private static let letters: [String: CGKeyCode] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05,
        "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
        "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F,
        "y": 0x10, "t": 0x11,
        "o": 0x1F, "u": 0x20, "i": 0x22, "p": 0x23,
        "l": 0x25, "j": 0x26, "k": 0x28,
        "n": 0x2D, "m": 0x2E,
    ]

    private static let digits: [String: CGKeyCode] = [
        "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17,
        "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
    ]

    private static let named: [String: CGKeyCode] = [
        "return": 0x24, "enter": 0x24,
        "tab": 0x30, "space": 0x31,
        "delete": 0x33, "backspace": 0x33,
        "escape": 0x35, "esc": 0x35,
        "forwarddelete": 0x75,
        "home": 0x73, "end": 0x77,
        "pageup": 0x74, "pagedown": 0x79,
        "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
        "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76,
        "f5": 0x60, "f6": 0x61, "f7": 0x62, "f8": 0x64,
        "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F,
        "f13": 0x69, "f14": 0x6B, "f15": 0x71,
        "f16": 0x6A, "f17": 0x40, "f18": 0x4F, "f19": 0x50,
        "f20": 0x5A,
        "f21": 0x5B, "f22": 0x5C, "f23": 0x5D, "f24": 0x5E,   // F21-F24 have no standard kVK_ constants; verify per layout
        "minus": 0x1B, "-": 0x1B,
        "equal": 0x18, "=": 0x18,
        "[": 0x21, "]": 0x1E,
        "\\": 0x2A, "/": 0x2C, ";": 0x29, "'": 0x27, ",": 0x2B, ".": 0x2F,
    ]

    private static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand,
        "shift": .maskShift,
        "alt": .maskAlternate, "option": .maskAlternate, "opt": .maskAlternate,
        "ctrl": .maskControl, "control": .maskControl,
        "fn": .maskSecondaryFn,
    ]

    public static func keyCode(for name: String) -> CGKeyCode? {
        let k = name.lowercased()
        if let c = letters[k] { return c }
        if let c = digits[k] { return c }
        if let c = named[k] { return c }
        return nil
    }

    public static func modifierFlag(for name: String) -> CGEventFlags? {
        modifiers[name.lowercased()]
    }

    public static func partition(_ names: [String]) -> Partition {
        var mods: [CGEventFlags] = []
        var keys: [CGKeyCode] = []
        for n in names {
            if let m = modifierFlag(for: n) { mods.append(m); continue }
            if let k = keyCode(for: n) { keys.append(k); continue }
        }
        return Partition(modifiers: mods, keys: keys)
    }
}
```

- [ ] **Step 4: Run tests**

Run: `swift test --filter KeyCodeMapTests`
Expected: all 8 tests pass.

- [ ] **Step 5: Commit**

```bash
git add Sources/ACK05Core/Actions/KeyCodeMap.swift Tests/ACK05CoreTests/KeyCodeMapTests.swift
git commit -m "feat(actions): friendly key-name to CGKeyCode/modifier map"
```

---

## Task 8: `ActionExecutor` trait + 7 action types

**Files:**
- Create: `Sources/ACK05Core/Actions/ActionExecutor.swift`
- Create: `Sources/ACK05Core/Actions/KeystrokeAction.swift`
- Create: `Sources/ACK05Core/Actions/ShellAction.swift`
- Create: `Sources/ACK05Core/Actions/AppLaunchAction.swift`
- Create: `Sources/ACK05Core/Actions/AppleScriptAction.swift`
- Create: `Sources/ACK05Core/Actions/TextAction.swift`
- Create: `Sources/ACK05Core/Actions/SystemAction.swift`
- Create: `Sources/ACK05Core/Actions/ScrollAction.swift`

All 7 action files conform to a single `ActionExecutor` protocol so the dispatcher (Task 9) stays uniform. These are effectful wrappers — they're tested via manual physical verification, not unit tests (unit-testing `CGEvent.post` is low-value).

- [ ] **Step 1: Define protocol**

Create `Sources/ACK05Core/Actions/ActionExecutor.swift`:

```swift
import Foundation
import os

public protocol ActionExecutor {
    func execute() throws
}

enum ActionLog {
    static let logger = Logger(subsystem: "dev.sodae.ack05", category: "Action")
}
```

- [ ] **Step 2: KeystrokeAction**

Create `Sources/ACK05Core/Actions/KeystrokeAction.swift`:

```swift
import Foundation
import CoreGraphics

public struct KeystrokeAction: ActionExecutor {
    public let keys: [String]
    public init(keys: [String]) { self.keys = keys }

    public enum Error: Swift.Error, Equatable {
        case unknownKey(String)
        case noPrimaryKey
    }

    public func execute() throws {
        let parts = KeyCodeMap.partition(keys)
        guard let primary = parts.keys.first else {
            throw Error.noPrimaryKey
        }
        let flags = parts.modifiers.reduce(CGEventFlags()) { $0.union($1) }
        let source = CGEventSource(stateID: .hidSystemState)

        let down = CGEvent(keyboardEventSource: source, virtualKey: primary, keyDown: true)
        down?.flags = flags
        down?.post(tap: .cghidEventTap)

        let up = CGEvent(keyboardEventSource: source, virtualKey: primary, keyDown: false)
        up?.flags = flags
        up?.post(tap: .cghidEventTap)
    }
}
```

- [ ] **Step 3: ShellAction**

Create `Sources/ACK05Core/Actions/ShellAction.swift`:

```swift
import Foundation

public struct ShellAction: ActionExecutor {
    public let command: String
    public init(command: String) { self.command = command }

    public func execute() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", command]
        let stderr = Pipe()
        p.standardError = stderr
        try p.run()
        // Fire-and-forget: we don't block on wait. Errors are logged asynchronously.
        p.terminationHandler = { proc in
            if proc.terminationStatus != 0 {
                let data = stderr.fileHandleForReading.readDataToEndOfFile()
                let msg = String(data: data, encoding: .utf8) ?? ""
                ActionLog.logger.error("shell exited \(proc.terminationStatus): \(msg, privacy: .public)")
            }
        }
    }
}
```

- [ ] **Step 4: AppLaunchAction**

Create `Sources/ACK05Core/Actions/AppLaunchAction.swift`:

```swift
import Foundation
import AppKit

public struct AppLaunchAction: ActionExecutor {
    public let bundleId: String
    public init(bundleId: String) { self.bundleId = bundleId }

    public enum Error: Swift.Error, Equatable { case bundleNotFound }

    public func execute() throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            throw Error.bundleNotFound
        }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { _, error in
            if let error {
                ActionLog.logger.error("openApplication failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
```

- [ ] **Step 5: AppleScriptAction**

Create `Sources/ACK05Core/Actions/AppleScriptAction.swift`:

```swift
import Foundation

public struct AppleScriptAction: ActionExecutor {
    public let source: String
    public init(source: String) { self.source = source }

    public enum Error: Swift.Error {
        case compileOrRuntime(NSDictionary)
    }

    public func execute() throws {
        guard let script = NSAppleScript(source: source) else {
            throw Error.compileOrRuntime([:])
        }
        var errorInfo: NSDictionary?
        _ = script.executeAndReturnError(&errorInfo)
        if let errorInfo {
            ActionLog.logger.error("applescript error: \(errorInfo, privacy: .public)")
            throw Error.compileOrRuntime(errorInfo)
        }
    }
}
```

- [ ] **Step 6: TextAction**

Create `Sources/ACK05Core/Actions/TextAction.swift`:

```swift
import Foundation
import CoreGraphics

public struct TextAction: ActionExecutor {
    public let string: String
    public init(string: String) { self.string = string }

    public func execute() throws {
        let source = CGEventSource(stateID: .hidSystemState)
        for scalar in string.unicodeScalars {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
                  let up   = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false) else { continue }
            var utf16 = Array(String(scalar).utf16)
            down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: &utf16)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }
}
```

- [ ] **Step 7: SystemAction**

Create `Sources/ACK05Core/Actions/SystemAction.swift`:

```swift
import Foundation
import AppKit
import CoreGraphics

public struct SystemActionExecutor: ActionExecutor {
    public let kind: SystemActionKind
    public init(kind: SystemActionKind) { self.kind = kind }

    private func postAuxKey(_ nx: Int32) {
        let down = NSEvent.otherEvent(with: .systemDefined,
                                      location: .zero,
                                      modifierFlags: NSEvent.ModifierFlags(rawValue: 0xA00),
                                      timestamp: 0, windowNumber: 0, context: nil,
                                      subtype: 8,
                                      data1: Int((nx << 16) | (0xA << 8)),
                                      data2: -1)
        let up = NSEvent.otherEvent(with: .systemDefined,
                                    location: .zero,
                                    modifierFlags: NSEvent.ModifierFlags(rawValue: 0xB00),
                                    timestamp: 0, windowNumber: 0, context: nil,
                                    subtype: 8,
                                    data1: Int((nx << 16) | (0xB << 8)),
                                    data2: -1)
        down?.cgEvent?.post(tap: .cghidEventTap)
        up?.cgEvent?.post(tap: .cghidEventTap)
    }

    public func execute() throws {
        switch kind {
        case .missionControl: try ShellAction(command: "open -a 'Mission Control'").execute()
        case .showDesktop:    try ShellAction(command: "open -a 'Mission Control' --args 1").execute()
        case .launchpad:      try ShellAction(command: "open -a Launchpad").execute()
        case .volumeUp:       postAuxKey(0)
        case .volumeDown:     postAuxKey(1)
        case .mute:           postAuxKey(7)
        case .brightnessUp:   postAuxKey(2)
        case .brightnessDown: postAuxKey(3)
        case .playPause:      postAuxKey(16)
        case .nextTrack:      postAuxKey(17)
        case .previousTrack:  postAuxKey(18)
        }
    }
}
```

- [ ] **Step 8: ScrollAction**

Create `Sources/ACK05Core/Actions/ScrollAction.swift`:

```swift
import Foundation
import CoreGraphics

public struct ScrollAction: ActionExecutor {
    public let direction: ScrollDirection
    public let amount: Int
    public init(direction: ScrollDirection, amount: Int) {
        self.direction = direction
        self.amount = amount
    }

    public func execute() throws {
        let vertical: Int32
        let horizontal: Int32
        switch direction {
        case .up:    vertical = Int32(amount);     horizontal = 0
        case .down:  vertical = Int32(-amount);    horizontal = 0
        case .right: vertical = 0;                 horizontal = Int32(amount)
        case .left:  vertical = 0;                 horizontal = Int32(-amount)
        }
        let event = CGEvent(scrollWheelEvent2Source: nil,
                            units: .line,
                            wheelCount: 2,
                            wheel1: vertical,
                            wheel2: horizontal,
                            wheel3: 0)
        event?.post(tap: .cghidEventTap)
    }
}
```

- [ ] **Step 9: Build**

Run: `swift build`
Expected: `Build complete!`

- [ ] **Step 10: Commit**

```bash
git add Sources/ACK05Core/Actions/
git commit -m "feat(actions): implement all 7 action executors"
```

---

## Task 9: `ActionDispatcher` (Action → ActionExecutor)

**Files:**
- Create: `Sources/ACK05Core/Dispatch/ActionDispatcher.swift`
- Create: `Tests/ACK05CoreTests/ActionDispatcherTests.swift`

- [ ] **Step 1: Write failing tests**

Create `Tests/ACK05CoreTests/ActionDispatcherTests.swift`:

```swift
import XCTest
@testable import ACK05Core

final class ActionDispatcherTests: XCTestCase {

    func test_dispatch_usesActiveProfileBinding() {
        let profile = Profile(id: "p", name: "P", bindings: [.b1: .shell(command: "true")])
        let config = Config(version: 1,
                            activeProfileId: "p",
                            profileCycleButton: nil,
                            appOverrides: [],
                            profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { action in
            dispatched.append(action)
        }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .pressed))
        XCTAssertEqual(dispatched, [.shell(command: "true")])
    }

    func test_dispatch_releaseEventIgnored() {
        let profile = Profile(id: "p", name: "P", bindings: [.b1: .shell(command: "true")])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .released))
        XCTAssertEqual(dispatched, [])
    }

    func test_dispatch_unboundButton_emitsNothing() {
        let profile = Profile(id: "p", name: "P", bindings: [:])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .b1, kind: .pressed))
        XCTAssertEqual(dispatched, [])
    }

    func test_dispatch_pulseFires_once() {
        let profile = Profile(id: "p", name: "P", bindings: [.dialCW: .scroll(direction: .up, amount: 3)])
        let config = Config(version: 1, activeProfileId: "p", profileCycleButton: nil,
                            appOverrides: [], profiles: [profile])
        var dispatched: [Action] = []
        let dispatcher = ActionDispatcher(config: config) { dispatched.append($0) }
        dispatcher.handle(event: ButtonEvent(button: .dialCW, kind: .pulse))
        XCTAssertEqual(dispatched, [.scroll(direction: .up, amount: 3)])
    }
}
```

- [ ] **Step 2: Run — confirm failure**

Run: `swift test --filter ActionDispatcherTests`
Expected: compile error.

- [ ] **Step 3: Implement `ActionDispatcher`**

Create `Sources/ACK05Core/Dispatch/ActionDispatcher.swift`:

```swift
import Foundation
import os

public final class ActionDispatcher {
    public var config: Config
    private let sink: (Action) -> Void
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "Dispatcher")

    /// - Parameters:
    ///   - config: the loaded config. Mutate in place via `reload(config:)` for hot-swaps.
    ///   - sink: where to send resolved actions. Production wiring will call
    ///           `Self.executor(for:).execute()`; tests inject a recording closure.
    public init(config: Config, sink: @escaping (Action) -> Void) {
        self.config = config
        self.sink = sink
    }

    public func reload(config: Config) { self.config = config }

    public func handle(event: ButtonEvent) {
        // Skip release edges; actions fire on press or pulse only.
        guard event.kind != .released else { return }

        guard let profile = config.profiles.first(where: { $0.id == config.activeProfileId }) else {
            log.error("active profile \(self.config.activeProfileId, privacy: .public) not found")
            return
        }
        guard let wrapped = profile.bindings[event.button], let action = wrapped else { return }
        sink(action)
    }

    public static func executor(for action: Action) -> ActionExecutor {
        switch action {
        case .keystroke(let keys):         return KeystrokeAction(keys: keys)
        case .shell(let command):          return ShellAction(command: command)
        case .appLaunch(let bundleId):     return AppLaunchAction(bundleId: bundleId)
        case .applescript(let source):     return AppleScriptAction(source: source)
        case .text(let string):            return TextAction(string: string)
        case .system(let kind):            return SystemActionExecutor(kind: kind)
        case .scroll(let dir, let amount): return ScrollAction(direction: dir, amount: amount)
        }
    }
}
```

- [ ] **Step 4: Run tests**

Run: `swift test`
Expected: every test passes (ReportParser + KeyCodeMap + ConfigStore + ActionCodable + ActionDispatcher).

- [ ] **Step 5: Commit**

```bash
git add Sources/ACK05Core/Dispatch/ActionDispatcher.swift Tests/ACK05CoreTests/ActionDispatcherTests.swift
git commit -m "feat(dispatch): ActionDispatcher resolves events against active profile"
```

---

## Task 10: Wire up `ack05d`

**Files:**
- Modify: `Sources/ack05d/main.swift`

- [ ] **Step 1: Replace `main.swift` with the real daemon loop**

Replace the contents of `Sources/ack05d/main.swift`:

```swift
import Foundation
import ACK05Core
import os

let log = Logger(subsystem: "dev.sodae.ack05", category: "main")

let configStore = ConfigStore(path: ConfigStore.defaultPath)
let config: Config
do {
    config = try configStore.load()
    log.info("loaded config with \(config.profiles.count) profiles, active=\(config.activeProfileId, privacy: .public)")
} catch {
    log.error("failed to load config: \(error.localizedDescription, privacy: .public)")
    exit(1)
}

let dispatcher = ActionDispatcher(config: config) { action in
    do {
        try ActionDispatcher.executor(for: action).execute()
    } catch {
        log.error("action failed: \(String(describing: action), privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
}

let device = HIDDevice()
device.onEvent = { event in
    log.debug("event \(String(describing: event.button), privacy: .public) \(String(describing: event.kind), privacy: .public)")
    dispatcher.handle(event: event)
}
device.onConnectionChange = { connected in
    log.info(connected ? "device connected" : "device disconnected")
}

do {
    try device.start()
    log.info("ack05d running — press Ctrl+C to exit")
} catch {
    log.error("HID start failed: \(error.localizedDescription, privacy: .public)")
    exit(1)
}

CFRunLoopRun()
```

- [ ] **Step 2: Remove the bootstrap placeholder**

Run: `rm Sources/ACK05Core/_Package.swift`

(We have real sources now — the placeholder is no longer needed.)

- [ ] **Step 3: Build**

Run: `swift build`
Expected: `Build complete!`

- [ ] **Step 4: Manual physical verification**

With ACK05 paired over Bluetooth, Input Monitoring and Accessibility granted to Terminal:

Run: `swift run ack05d`
Expected `log.info` / `log.debug` messages in Console.app (filter by `subsystem:dev.sodae.ack05`), and:
- Press B1 in a text field → F14 lands (or whatever is mapped in `~/Library/Application Support/ack05/config.json`).
- Rotate dial CW over a scrollable view → scrolls up 3 lines per click.
- Press B3 → launches Safari.
- Change a `b4` binding in the JSON to `shell` → need to restart daemon for now (live-reload is Plan B).

- [ ] **Step 5: Commit**

```bash
git add Sources/ack05d/main.swift Sources/ACK05Core
git rm Sources/ACK05Core/_Package.swift 2>/dev/null || true
git commit -m "feat(daemon): wire HIDDevice + Dispatcher + config into ack05d"
```

---

## Self-review checklist (for whoever executes this plan)

After Task 10 passes the physical verification:

- [ ] `swift test` green, all suites.
- [ ] `swift build -c release` succeeds.
- [ ] Fresh `config.json` at default path gets seeded on first run.
- [ ] All 7 action types exercised at least once with a real device.
- [ ] Parser fixtures match the byte map in `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md` §2.
- [ ] M1 spike results appended to the spec (§12).
- [ ] No `TODO` / `FIXME` / `TBD` left in code.
- [ ] README has accurate build + run instructions.

If all checked, this plan's deliverable is complete. Proceed to write Plan B (M4 + M5 + M6) with real knowledge from Plan A's implementation.

---

## What Plan B will cover

- `ProfileResolver` + `AppWatcher` (M4)
- SwiftUI menu-bar app + preferences UI + live-press visualizer (M5)
- XPC server/client between daemon and UI (M5)
- LaunchAgent install, ad-hoc signing, README polish, release packaging (M6)

Plan B is written **after** Plan A's Task 10 completes, because the UI details and XPC contract sharpen once the core types are proven against the real device.
