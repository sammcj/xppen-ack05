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
