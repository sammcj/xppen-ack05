#!/usr/bin/env swift
// USB bitmask spike.
//
// Over USB the ACK05 exposes a vendor collection on usage page 0xFF0A that BLE
// never publishes. Sending a magic output report switches the device out of
// keyboard emulation into per-button bitmask reporting. The packet below was
// sniffed from the official XP-Pen application's USB traffic by the kymars
// Rust driver, which is also where the bit layout comes from.
//
// Structure is before/after so the result is unambiguous:
//   phase 1  baseline capture, device untouched
//   phase 2  send the magic packet
//   phase 3  capture again, decoded against the known bit layout
//
// Open question this is meant to answer: kymars decodes ten buttons plus the
// dial and never accounts for K11 (the dial click), yet libwacom lists eleven
// buttons including BTN_SOUTH. Phase 3 flags any bit that moves outside the
// known layout, which is where K11 would show up if it is there at all.
//
// The switch should not survive a replug. If the device ends up odd, unplug it.
//
//   swift scripts/spike-usb-bitmask.swift
import Foundation
import IOKit
import IOKit.hid

let VID: Int32 = 0x28BD
let PID: Int32 = 0x0202
let MAGIC: [UInt8] = [0x02, 0xb0, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]
let VENDOR_PAGE = 0xFF0A
let BUTTON_REPORT_MARKER: UInt8 = 0xF0   // kymars: buf[1] != 240 means "not a button report"
let STATUS_REPORT_MARKER: UInt8 = 0xF2   // jayphen: 0xF2 in byte 1 is a battery/status frame

/// Known bit positions, keyed by byte index in the raw frame, then bit mask.
///
/// K1..K10 and the dial come from kymars `src/xppen_hid/mod.rs`. The K11 bit
/// (byte 3, mask 0x04) comes from jayphen's `DeviceManager.swift`, which decodes
/// eleven buttons where kymars decodes ten. The two agree on every overlapping
/// bit, so the layout is corroborated by two independent implementations.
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

guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
    print("ERROR: IOHIDManagerOpen failed — grant Input Monitoring to the terminal running this")
    exit(1)
}
guard let deviceSet = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !deviceSet.isEmpty else {
    print("ERROR: no ACK05 found — is it plugged in?")
    exit(2)
}
let devices = Array(deviceSet)

func page(_ d: IOHIDDevice) -> Int { (IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1 }
func usage(_ d: IOHIDDevice) -> Int { (IOHIDDeviceGetProperty(d, kIOHIDPrimaryUsageKey as CFString) as? Int) ?? -1 }
func label(_ d: IOHIDDevice) -> String { String(format: "up=0x%02X u=0x%02X", page(d), usage(d)) }

print("=== collections ===")
for d in devices {
    let transport = (IOHIDDeviceGetProperty(d, kIOHIDTransportKey as CFString) as? String) ?? "?"
    let maxIn = (IOHIDDeviceGetProperty(d, kIOHIDMaxInputReportSizeKey as CFString) as? Int) ?? -1
    print("  \(label(d)) transport=\(transport) maxInput=\(maxIn)")
}

final class Capture {
    var phase = 1
    var counts: [Int: Int] = [1: 0, 2: 0, 3: 0]
    var shapes: [Int: Set<String>] = [1: [], 2: [], 3: []]
    /// Bit positions seen set in phase 3 that the known layout does not explain.
    var unknownBits: Set<String> = []
    var sawBitmask = false
}
let capture = Capture()

/// Decode a bitmask frame, naming known bits and flagging anything unaccounted for.
func decodeBitmask(_ bytes: [UInt8]) -> String {
    var named: [String] = []
    var unknown: [String] = []
    for (i, byte) in bytes.enumerated() where byte != 0 {
        // buf[0] is the report ID and buf[1] is the marker, neither carries button bits.
        if i <= 1 { continue }
        for bit in 0..<8 {
            let mask = UInt8(1 << bit)
            guard byte & mask != 0 else { continue }
            if let hit = KNOWN[i]?.first(where: { $0.0 == mask }) {
                named.append(hit.1)
            } else {
                let tag = String(format: "byte%d.bit%d(0x%02x)", i, bit, mask)
                unknown.append(tag)
                capture.unknownBits.insert(tag)
            }
        }
    }
    if named.isEmpty && unknown.isEmpty { return "(all clear — release)" }
    var out = named.joined(separator: "+")
    if !unknown.isEmpty {
        out += (named.isEmpty ? "" : " ") + "UNKNOWN[" + unknown.joined(separator: ",") + "]"
    }
    return out
}

var buffers: [UnsafeMutablePointer<UInt8>] = []
for d in devices {
    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 128)
    buffers.append(buf)
    let tag = label(d)
    let box = UnsafeMutablePointer<CChar>.allocate(capacity: tag.utf8.count + 1)
    strcpy(box, tag)

    IOHIDDeviceRegisterInputReportCallback(d, buf, 128, { ctx, _, _, _, reportID, report, length in
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        let tag = ctx.map { String(cString: $0.assumingMemoryBound(to: CChar.self)) } ?? "?"
        let hex = bytes.map { String(format: "%02x", $0) }.joined(separator: " ")

        capture.counts[capture.phase, default: 0] += 1
        capture.shapes[capture.phase, default: []].insert("\(tag) id=0x\(String(format: "%02x", reportID))")

        // A bitmask frame is marked by 0xF0 in byte 1. IOHIDManager strips the
        // report ID from the buffer, so the marker lands at index 0 here — check
        // both positions rather than guessing which convention this build uses.
        let isBitmask = (bytes.count > 1 && bytes[1] == BUTTON_REPORT_MARKER)
                     || (bytes.count > 0 && bytes[0] == BUTTON_REPORT_MARKER)
        let isStatus = (bytes.count > 1 && bytes[1] == STATUS_REPORT_MARKER)
                    || (bytes.count > 0 && bytes[0] == STATUS_REPORT_MARKER)
        if isStatus {
            print("  \(tag) id=0x\(String(format: "%02x", reportID))  \(hex)")
            print("      STATUS frame (0xF2) — battery or device state, not a button")
        } else if isBitmask {
            capture.sawBitmask = true
            // Normalise so index 1 is the marker, matching kymars' layout.
            let frame = bytes[0] == BUTTON_REPORT_MARKER
                ? [UInt8(truncatingIfNeeded: reportID)] + bytes
                : bytes
            print("  \(tag) id=0x\(String(format: "%02x", reportID))  \(hex)")
            print("      BITMASK -> \(decodeBitmask(frame))")
        } else {
            print("  \(tag) id=0x\(String(format: "%02x", reportID)) len=\(length)  \(hex)")
        }
    }, UnsafeMutableRawPointer(box))
}

print("""

=== PHASE 1: baseline (15s) ===
Press a few buttons and the dial click. This is the device as it is now.
""")
CFRunLoopRunInMode(.defaultMode, 15.0, false)

print("\n=== PHASE 2: sending magic packet ===")
print("  payload: \(MAGIC.map { String(format: "%02x", $0) }.joined(separator: " "))")
capture.phase = 2

// Vendor collection first — that is where kymars sends it.
let ordered = devices.sorted { (page($0) == VENDOR_PAGE ? 0 : 1) < (page($1) == VENDOR_PAGE ? 0 : 1) }
var anySuccess = false
var vendorAccepted = false
for d in ordered {
    let isVendor = page(d) == VENDOR_PAGE
    print("  \(label(d))\(isVendor ? "   <-- vendor collection" : "")")

    // hidapi sends the full buffer including the leading report-ID byte when that
    // byte is non-zero, so mirror that exactly rather than stripping it.
    let out = MAGIC.withUnsafeBufferPointer { p -> IOReturn in
        IOHIDDeviceSetReport(d, kIOHIDReportTypeOutput, CFIndex(MAGIC[0]), p.baseAddress!, MAGIC.count)
    }
    print("    Output  SetReport: \(out == kIOReturnSuccess ? "OK" : String(format: "FAILED (0x%x)", out))")

    let feat = MAGIC.withUnsafeBufferPointer { p -> IOReturn in
        IOHIDDeviceSetReport(d, kIOHIDReportTypeFeature, CFIndex(MAGIC[0]), p.baseAddress!, MAGIC.count)
    }
    print("    Feature SetReport: \(feat == kIOReturnSuccess ? "OK" : String(format: "FAILED (0x%x)", feat))")

    if out == kIOReturnSuccess || feat == kIOReturnSuccess {
        anySuccess = true
        if isVendor { vendorAccepted = true }
    }
}
if !anySuccess { print("\n  No SetReport was accepted on any collection.") }

print("""

=== PHASE 3: after the switch (30s) ===
Press K1 through K10 in order, then the dial click (K11), then rotate both ways.
Watch for BITMASK lines. Anything tagged UNKNOWN[...] is a bit kymars does not
decode — that is the K11 candidate.
""")
capture.phase = 3
CFRunLoopRunInMode(.defaultMode, 30.0, false)

print("\n=== summary ===")
print("frames: phase1=\(capture.counts[1] ?? 0)  phase3=\(capture.counts[3] ?? 0)")
print("phase 1 sources: \((capture.shapes[1] ?? []).sorted().joined(separator: ", "))")
print("phase 3 sources: \((capture.shapes[3] ?? []).sorted().joined(separator: ", "))")

if capture.sawBitmask {
    print("\nBITMASK MODE REACHED. The 0xFF0A collection is emitting marked frames.")
    if capture.unknownBits.isEmpty {
        print("No unexplained bits. K11 appears not to be reported even in bitmask mode,")
        print("which means libwacom's BTN_SOUTH is either aspirational or set some other way.")
    } else {
        print("Unexplained bits seen: \(capture.unknownBits.sorted().joined(separator: ", "))")
        print("If one of these tracked your K11 presses, that is the dial-click bit.")
    }
} else if vendorAccepted {
    print("\nThe vendor collection accepted the write but never emitted a marked frame.")
    print("Possibly the wrong report ID, or macOS is not delivering vendor input reports.")
} else if anySuccess {
    print("\nSomething accepted the write, but not the vendor collection, and nothing changed.")
} else {
    print("\nNo write accepted and no change. Bitmask mode is not reachable this way on macOS.")
    print("Most likely macOS is holding the vendor collection open, or SetReport needs exclusive access.")
}
print("\nUnplug and replug the device to return it to its normal mode.")
