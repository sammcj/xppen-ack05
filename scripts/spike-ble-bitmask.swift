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

// Install input-report callback on every matched device before sending the magic packet.
// We keep the buffers alive via a strong-referenced array at file scope for the run-loop duration.
var reportBuffers: [UnsafeMutablePointer<UInt8>] = []
for device in devices {
    let bufferSize = 64
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    reportBuffers.append(buffer)
    IOHIDDeviceRegisterInputReportCallback(device, buffer, bufferSize, { _, _, _, _, reportID, report, length in
        let bytes = Array(UnsafeBufferPointer(start: report, count: length))
        let hex = bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
        print("report id=0x\(String(format: "%02x", reportID)) len=\(length) bytes=\(hex)")
    }, nil)
}

// Try sending the magic packet on every matched device, since on BLE the vendor
// collection (usagePage 0xFF0A) may not be exposed. We'll compare behaviour
// before/after the packet to see if the device changes report format.
for device in devices {
    let usagePage = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsagePageKey as CFString) as? Int) ?? -1
    let usage     = (IOHIDDeviceGetProperty(device, kIOHIDPrimaryUsageKey     as CFString) as? Int) ?? -1
    print("attempting SetReport on device usagePage=0x\(String(usagePage, radix: 16)) usage=0x\(String(usage, radix: 16))")

    // Output report, reportID = 0x02 (the first byte of MAGIC)
    let outputResult = MAGIC.withUnsafeBufferPointer { ptr -> IOReturn in
        IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(MAGIC[0]), ptr.baseAddress!, MAGIC.count)
    }
    print("  Output SetReport: \(outputResult == kIOReturnSuccess ? "OK" : "FAILED (\(String(format: "0x%x", outputResult)))")")

    // Feature report fallback, same payload
    let featureResult = MAGIC.withUnsafeBufferPointer { ptr -> IOReturn in
        IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(MAGIC[0]), ptr.baseAddress!, MAGIC.count)
    }
    print("  Feature SetReport: \(featureResult == kIOReturnSuccess ? "OK" : "FAILED (\(String(format: "0x%x", featureResult)))")")
}

print("--- listening for 30 s — press every button, rotate + click the dial ---")
CFRunLoopRunInMode(.defaultMode, 30.0, false)
