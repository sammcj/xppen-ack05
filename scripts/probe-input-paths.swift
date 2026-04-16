#!/usr/bin/env swift
// Probe both input paths simultaneously over 30 s so one button-press pass
// tells us which of Approach 2a (IOHIDManager on keyboard collection) and
// Approach 2b (CGEventTap) actually delivers ACK05 events on this macOS.
//
// Expected printouts:
//   [IOHID] id=0x06 len=8 bytes=...  ← Approach 2a works
//   [TAP]   keyDown keyCode=... flags=...  ← Approach 2b works
//
// Press every button and spin the dial during the 30 s window.
import Foundation
import IOKit
import IOKit.hid
import CoreGraphics

let VID: Int32 = 0x28BD
let PID: Int32 = 0x0202

// --- IOHIDManager path --------------------------------------------------
let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
let match: [String: Any] = [
    kIOHIDVendorIDKey as String: VID,
    kIOHIDProductIDKey as String: PID,
]
IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

guard IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
    print("[IOHID] ERROR: open failed (grant Input Monitoring)"); exit(1)
}

var reportBuffers: [UnsafeMutablePointer<UInt8>] = []
if let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> {
    print("[IOHID] matched \(devices.count) device(s)")
    for device in devices {
        let bufferSize = 64
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        reportBuffers.append(buffer)
        IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, { _, _, _, _, reportID, report, length in
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            let hex = bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
            print("[IOHID] id=0x\(String(format: "%02x", reportID)) len=\(length) bytes=\(hex)")
        }, nil)
    }
} else {
    print("[IOHID] no matching device (pair the remote first)")
}

// --- CGEventTap path ----------------------------------------------------
let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
                     | (1 << CGEventType.keyUp.rawValue)
                     | (1 << CGEventType.flagsChanged.rawValue)
                     | (1 << CGEventType.scrollWheel.rawValue)

guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap,
                                  place: .headInsertEventTap,
                                  options: .listenOnly,
                                  eventsOfInterest: mask,
                                  callback: { _, type, event, _ in
    switch type {
    case .keyDown, .keyUp:
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags.rawValue
        print("[TAP] \(type == .keyDown ? "keyDown " : "keyUp   ") keyCode=\(keyCode) flags=0x\(String(flags, radix: 16))")
    case .flagsChanged:
        print("[TAP] flags    flags=0x\(String(event.flags.rawValue, radix: 16))")
    case .scrollWheel:
        let dy = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let dx = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        print("[TAP] scroll   dy=\(dy) dx=\(dx)")
    default: break
    }
    return Unmanaged.passUnretained(event)
}, userInfo: nil) else {
    print("[TAP] ERROR: tapCreate returned nil (grant Accessibility and restart terminal)")
    exit(2)
}

let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
CGEvent.tapEnable(tap: tap, enable: true)

print("--- listening 30 s — press every button + rotate + click dial ---")
CFRunLoopRunInMode(.defaultMode, 30.0, false)
print("--- done ---")
