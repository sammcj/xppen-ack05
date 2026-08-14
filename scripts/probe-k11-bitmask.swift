#!/usr/bin/env swift
// K11 in bitmask mode.
//
// spike-usb-bitmask.swift confirmed the mode switch works and that K1..K10 and
// the dial land exactly where kymars says. K11 (the dial click) never appeared,
// but that run did not isolate it. jayphen's driver decodes K11 at byte 3 mask
// 0x04; libwacom declares eleven buttons. This checks whether that bit is real.
//
// Switches to bitmask mode, then listens and reports ONLY what changes, naming
// known bits and loudly flagging anything unaccounted for.
//
//   swift scripts/probe-k11-bitmask.swift
import Foundation
import IOKit
import IOKit.hid

let VID: Int32 = 0x28BD
let PID: Int32 = 0x0202
let MAGIC: [UInt8] = [0x02, 0xb0, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
let VENDOR_PAGE = 0xFF0A

let KNOWN: [Int: [(UInt8, String)]] = [
    2: [(0x01, "K1"), (0x02, "K2"), (0x04, "K3"), (0x08, "K4"),
        (0x10, "K5"), (0x20, "K6"), (0x40, "K7"), (0x80, "K8")],
    3: [(0x01, "K9"), (0x02, "K10"), (0x04, "K11/dial-click")],
    7: [(0x01, "DIAL_CW"), (0x02, "DIAL_CCW")],
]

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
IOHIDManagerSetDeviceMatching(manager, [
    kIOHIDVendorIDKey as String: VID,
    kIOHIDProductIDKey as String: PID,
] as CFDictionary)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess,
      let deviceSet = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !deviceSet.isEmpty else {
    print("ERROR: no ACK05, or Input Monitoring not granted"); exit(1)
}
let devices = Array(deviceSet)
func page(_ d: IOHIDDevice) -> Int { (IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1 }

final class Seen {
    var frames = 0
    var namedHits: Set<String> = []
    var unknownHits: [String: Int] = [:]
    var rawUnknownFrames: [String] = []
    var nonVendorFrames = 0
}
let seen = Seen()

var buffers: [UnsafeMutablePointer<UInt8>] = []
for d in devices {
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 128)
    buffers.append(buf)
    let isVendor = page(d) == VENDOR_PAGE
    let ctx = UnsafeMutableRawPointer(bitPattern: isVendor ? 1 : 0)

    IOHIDDeviceRegisterInputReportCallback(d, buf, 128, { ctx, _, _, _, _, report, length in
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        guard UInt(bitPattern: ctx) == 1 else { seen.nonVendorFrames += 1; return }
        guard bytes.count > 1, bytes[1] == 0xF0 else { return }

        seen.frames += 1
        var named: [String] = []
        var unknown: [String] = []
        for (i, byte) in bytes.enumerated() where byte != 0 && i > 1 {
            for bit in 0..<8 {
                let mask = UInt8(1 << bit)
                guard byte & mask != 0 else { continue }
                if let hit = KNOWN[i]?.first(where: { $0.0 == mask }) {
                    named.append(hit.1)
                    seen.namedHits.insert(hit.1)
                } else {
                    let tag = String(format: "byte%d bit%d (0x%02x)", i, bit, mask)
                    unknown.append(tag)
                    seen.unknownHits[tag, default: 0] += 1
                }
            }
        }
        if named.isEmpty && unknown.isEmpty { return }   // release frame, ignore

        let hex = bytes.prefix(10).map { String(format: "%02x", $0) }.joined(separator: " ")
        if unknown.isEmpty {
            print("  \(named.joined(separator: "+"))")
        } else {
            print("  *** UNKNOWN BIT: \(unknown.joined(separator: ", "))\(named.isEmpty ? "" : "  (with \(named.joined(separator: "+")))")")
            print("      \(hex) ...")
            seen.rawUnknownFrames.append(hex)
        }
    }, ctx)
}

print("switching to bitmask mode...")
var ok = false
for d in devices where page(d) == VENDOR_PAGE {
    let r = MAGIC.withUnsafeBufferPointer { p -> IOReturn in
        IOHIDDeviceSetReport(d, kIOHIDReportTypeOutput, CFIndex(MAGIC[0]), p.baseAddress!, MAGIC.count)
    }
    ok = ok || r == kIOReturnSuccess
    print("  SetReport: \(r == kIOReturnSuccess ? "OK" : String(format: "FAILED (0x%x)", r))")
}
guard ok else { print("mode switch failed, aborting"); exit(2) }

print("""

=== press ONLY the dial click (K11), 20s ===
Short presses. Do not hold it — a 6 second hold starts Bluetooth pairing.
Press it maybe five times, firmly, with a pause between each.
""")
CFRunLoopRunInMode(.defaultMode, 20.0, false)

print("""

=== now press K9 five times, 15s ===
This is the control. K9 is a known-good bit, so if nothing registers here the
problem is the capture, not K11.
""")
CFRunLoopRunInMode(.defaultMode, 15.0, false)

print("\n=== result ===")
print("vendor button frames: \(seen.frames)")
print("keyboard-collection frames: \(seen.nonVendorFrames) (should be 0 in bitmask mode)")
print("named bits seen: \(seen.namedHits.sorted().joined(separator: ", "))")

if seen.namedHits.contains("K11/dial-click") {
    print("\nK11 CONFIRMED at byte 3 mask 0x04, matching jayphen's decoder.")
} else if !seen.unknownHits.isEmpty {
    print("\nK11 is NOT at byte 3 mask 0x04, but unexplained bits did appear:")
    for (tag, count) in seen.unknownHits.sorted(by: { $0.value > $1.value }) {
        print("  \(tag) x\(count)")
    }
    print("If the count roughly matches how many times you pressed K11, that is the bit.")
} else if seen.namedHits.contains("K9") {
    print("""

    K11 emits NOTHING in bitmask mode. The control worked (K9 registered), so the
    capture is fine — the dial click simply is not reported on this collection.

    That means jayphen's 0x04 bit is either a different firmware revision, or the
    dongle/BLE transport behaves differently to the cable. Fall back to treating
    K11 as unavailable, as martin's driver already does.
    """)
} else {
    print("\nNo bits registered at all. Something is wrong with the capture, not the device.")
}
