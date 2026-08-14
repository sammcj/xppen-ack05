import Foundation
import IOKit
import IOKit.hid
import os

/// Reads the ACK05 through its vendor HID collection (`usagePage=0xFF0A`).
///
/// The device boots emitting ordinary scancodes that also reach the focused app.
/// The mode-switch packet flips it to per-button bitmask reporting, which exposes
/// the dial click and stops the scancodes, so nothing needs suppressing.
///
/// USB only — the vendor collection is not published over Bluetooth, where
/// `KeyboardReportParser` remains the only option.
public final class VendorInputDevice {
    public static let vendorID: Int32 = 0x28BD
    public static let productID: Int32 = 0x0202
    public static let vendorUsagePage: Int32 = 0xFF0A

    /// Sniffed from XP-Pen's own driver by kymars. First byte is also the report ID.
    public static let modeSwitchPacket: [UInt8] = [0x02, 0xb0, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]

    public typealias EventHandler = (ButtonEvent) -> Void
    public typealias ConnectionHandler = (Bool) -> Void

    private let manager: IOHIDManager
    private var parser = BitmaskReportParser()
    private var reportBuffer = [UInt8](repeating: 0, count: 64)
    private var openedDevices: Set<IOHIDDevice> = []
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "VendorInput")

    public var onEvent: EventHandler?
    public var onConnectionChange: ConnectionHandler?

    public init() {
        self.manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    public enum StartError: Error {
        case managerOpenFailed(IOReturn)
    }

    public func start() throws {
        // Page only, no usage filter: tolerant of firmware variation, and cannot
        // collide with the keyboard (0x01) or digitizer (0x0D) collections.
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDDeviceUsagePageKey as String: Self.vendorUsagePage,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<VendorInputDevice>.fromOpaque(ctx).takeUnretainedValue().attach(device: device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<VendorInputDevice>.fromOpaque(ctx).takeUnretainedValue().detach(device: device)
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
                let me = Unmanaged<VendorInputDevice>.fromOpaque(ctx).takeUnretainedValue()
                let bytes = Array(UnsafeBufferPointer(start: report, count: length))
                me.handleReport(id: UInt8(truncatingIfNeeded: reportID), bytes: bytes)
            }, ctx)
        }

        // Switch on every attach, not once at startup, so replug and wake recover.
        switchToBitmaskMode(device: device)

        onConnectionChange?(true)
    }

    private func detach(device: IOHIDDevice) {
        openedDevices.remove(device)
        if openedDevices.isEmpty {
            onConnectionChange?(false)
        }
    }

    /// Feature is a fallback for firmware that refuses Output. Logged rather than
    /// thrown, since a later attach may still succeed.
    @discardableResult
    public func switchToBitmaskMode(device: IOHIDDevice) -> Bool {
        let packet = Self.modeSwitchPacket
        let reportID = CFIndex(packet[0])

        let outputResult = packet.withUnsafeBufferPointer { p -> IOReturn in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, reportID, p.baseAddress!, packet.count)
        }
        if outputResult == kIOReturnSuccess {
            log.info("bitmask mode enabled via output report")
            return true
        }

        let featureResult = packet.withUnsafeBufferPointer { p -> IOReturn in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, reportID, p.baseAddress!, packet.count)
        }
        if featureResult == kIOReturnSuccess {
            log.info("bitmask mode enabled via feature report")
            return true
        }

        log.error("""
            mode switch rejected (output 0x\(String(outputResult, radix: 16), privacy: .public), \
            feature 0x\(String(featureResult, radix: 16), privacy: .public)) — \
            device will keep sending scancodes
            """)
        return false
    }

    private func handleReport(id: UInt8, bytes: [UInt8]) {
        if BitmaskReportParser.isStatusFrame(bytes: bytes) {
            log.debug("status frame: \(bytes.prefix(8).map { String(format: "%02x", $0) }.joined(separator: " "), privacy: .public)")
            return
        }
        for event in parser.parse(reportID: id, bytes: bytes) {
            onEvent?(event)
        }
    }
}
