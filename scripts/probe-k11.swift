#!/usr/bin/env swift
// K11 hunt: match every HID collection the ACK05 exposes and dump every report.
// Run it, press *only* the dial click (K11) repeatedly, paste the output.
import Foundation
import IOKit
import IOKit.hid

let VID: Int32 = 0x28BD
let PID: Int32 = 0x0202

let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))

func match(up: Int32, u: Int32) -> [String: Any] {
    [
        kIOHIDVendorIDKey as String: VID,
        kIOHIDProductIDKey as String: PID,
        kIOHIDDeviceUsagePageKey as String: up,
        kIOHIDDeviceUsageKey as String: u,
    ]
}

let matches: [[String: Any]] = [
    match(up: 0x01, u: 0x02),   // Generic Desktop / Mouse
    match(up: 0x01, u: 0x06),   // Generic Desktop / Keyboard
    match(up: 0x0D, u: 0x02),   // Digitizer / Pen
    match(up: 0xFF0A, u: 0x01), // vendor (unlikely over BLE, but try)
]
IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
    print("ERROR: open failed"); exit(1)
}

guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, !devices.isEmpty else {
    print("ERROR: no devices matched"); exit(2)
}

print("matched \(devices.count) collection(s):")
var buffers: [UnsafeMutablePointer<UInt8>] = []
for (i, device) in devices.enumerated() {
    let up = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1
    let u  = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey as CFString) as? Int) ?? -1
    let tag = "COL\(i)[up=0x\(String(up, radix: 16)) u=0x\(String(u, radix: 16))]"
    print("  \(tag)")

    let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    buffers.append(buf)

    // Capture `tag` by copy in the callback via an intermediate boxed Swift String.
    let tagBox = UnsafeMutablePointer<CChar>.allocate(capacity: tag.count + 1)
    strcpy(tagBox, tag)

    IOHIDDeviceRegisterInputReportCallback(device, buf, 64, { ctx, _, _, _, reportID, report, length in
        let hex = Array(UnsafeBufferPointer(start: report, count: length))
            .map { String(format: "%02x", $0) }.joined(separator: " ")
        let tag = ctx.map { String(cString: $0.assumingMemoryBound(to: CChar.self)) } ?? "?"
        print("\(tag) id=0x\(String(format: "%02x", reportID)) len=\(length) bytes=\(hex)")
    }, UnsafeMutableRawPointer(tagBox))
}

print("--- listening 30 s — press ONLY the dial click (K11) ---")
CFRunLoopRunInMode(.defaultMode, 30.0, false)
print("--- done ---")
