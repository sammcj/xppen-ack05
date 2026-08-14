#!/usr/bin/env swift
// K11 discriminator check.
//
// K11 emits a bare null report on ID 0x06 with no scancode. So does the *release*
// of every other button. Detecting K11 therefore relies on "a null arrived while
// nothing was held" — which only holds if a normal press/release emits exactly ONE
// null. This script counts them so we know whether the simple check is enough or
// whether it needs a debounce window.
//
// Run it, then follow the prompts: a few normal button presses first, then K11.
//
//   swift scripts/probe-k11-nulls.swift
import Foundation
import IOKit
import IOKit.hid

let VID: Int32 = 0x28BD
let PID: Int32 = 0x0202

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey as String: VID,
    kIOHIDProductIDKey as String: PID,
] as CFDictionary)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
    print("ERROR: open failed (Input Monitoring not granted?)"); exit(1)
}
guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !devices.isEmpty else {
    print("ERROR: no ACK05 collections matched"); exit(2)
}

// Report descriptors, so we can see what the vendor collection actually declares.
print("=== collections ===")
for device in devices {
    let up = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1
    let u  = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int) ?? -1
    let max = (IOHIDDeviceGetProperty(device, kIOHIDMaxInputReportSizeKey as CFString) as? Int) ?? -1
    let transport = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String) ?? "?"
    print(String(format: "  up=0x%02X u=0x%02X maxInput=%d transport=%@", up, u, max, transport))
}

let start = Date()
func stamp() -> String { String(format: "%7.3fs", Date().timeIntervalSince(start)) }

final class Counter {
    var nulls = 0
    var nonNulls = 0
    var lastWasNull = true   // idle state is "nothing held"
    var consecutiveNulls = 0
    var maxConsecutiveNulls = 0
}
let counter = Counter()

var buffers: [UnsafeMutablePointer<UInt8>] = []
for device in devices {
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    buffers.append(buf)
    let ctx = UnsafeMutableRawPointer(Unmanaged.passUnretained(counter).toOpaque())

    IOHIDDeviceRegisterInputReportCallback(device, buf, 64, { ctx, _, _, _, reportID, report, length in
        guard reportID == 0x06 else { return }
        guard let ctx else { return }
        let c = Unmanaged<Counter>.fromOpaque(ctx).takeUnretainedValue()

        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        let isNull = bytes.allSatisfy { $0 == 0 }
        let hex = bytes.map { String(format: "%02x", $0) }.joined(separator: " ")

        if isNull {
            c.nulls += 1
            c.consecutiveNulls += 1
            c.maxConsecutiveNulls = max(c.maxConsecutiveNulls, c.consecutiveNulls)
            let verdict = c.lastWasNull ? "  <-- NULL WITH NOTHING HELD (K11 candidate)" : "  (release)"
            print("NULL    \(hex)\(verdict)")
        } else {
            c.nonNulls += 1
            c.consecutiveNulls = 0
            print("PRESS   \(hex)")
        }
        c.lastWasNull = isNull
    }, ctx)
}

func phase(_ label: String, seconds: Double) {
    print("\n--- \(label) (\(Int(seconds))s) ---")
    CFRunLoopRunInMode(.defaultMode, seconds, false)
}

print("\nNote: the report ID byte is stripped by IOHIDManager, so an 8-byte frame")
print("shows here as 7 bytes of payload. All-zero payload = null report.\n")

phase("PHASE 1: press and release K8 (bottom left) three times, slowly", seconds: 15)
let afterPhase1 = (nulls: counter.nulls, nonNulls: counter.nonNulls, maxRun: counter.maxConsecutiveNulls)

phase("PHASE 2: press K11 (dial centre, SHORT presses) three times", seconds: 15)

print("\n=== summary ===")
print("phase 1 (normal button): \(afterPhase1.nonNulls) press frames, \(afterPhase1.nulls) nulls, longest null run \(afterPhase1.maxRun)")
print("phase 2 (K11):           \(counter.nonNulls - afterPhase1.nonNulls) press frames, \(counter.nulls - afterPhase1.nulls) nulls")
print("longest consecutive null run overall: \(counter.maxConsecutiveNulls)")
print("""

Interpretation:
  - phase 1 nulls == phase 1 press frames, longest run 1
      -> one null per release. Simple "null while nothing held" check is safe.
  - longest run > 1
      -> releases emit repeated nulls; K11 detection needs a debounce window.
  - phase 2 shows nulls but no press frames
      -> confirms K11 is null-only, as captured earlier.
""")
