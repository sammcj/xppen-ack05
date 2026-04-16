import Foundation
import IOKit
import IOKit.hid
import CoreGraphics
import os

/// Replaces `HIDDevice` for the Approach 2a input path: matches the ACK05 on its
/// keyboard collection (`usagePage=0x01`, `usage=0x06`), parses incoming 8-byte HID
/// keyboard reports into `ButtonEvent`s, and coordinates with a `KeystrokeSuppressor`
/// so the underlying Ctrl+S / Ctrl+Z etc. don't also reach the focused app.
public final class KeyboardInputDevice {
    public static let vendorID: Int32 = 0x28BD
    public static let productID: Int32 = 0x0202
    public static let keyboardUsagePage: Int32 = 0x01
    public static let keyboardUsage: Int32 = 0x06

    public typealias EventHandler = (ButtonEvent) -> Void
    public typealias ConnectionHandler = (Bool) -> Void

    private let manager: IOHIDManager
    private let suppressor: KeystrokeSuppressor
    private var parser = KeyboardReportParser()
    private var reportBuffer = [UInt8](repeating: 0, count: 64)
    private var openedDevices: Set<IOHIDDevice> = []
    private var previousModifierByte: UInt8 = 0
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "KeyboardInput")

    public var onEvent: EventHandler?
    public var onConnectionChange: ConnectionHandler?

    public init(suppressor: KeystrokeSuppressor) {
        self.suppressor = suppressor
        self.manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    public enum StartError: Error {
        case managerOpenFailed(IOReturn)
    }

    public func start() throws {
        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDDeviceUsagePageKey as String: Self.keyboardUsagePage,
            kIOHIDDeviceUsageKey as String: Self.keyboardUsage,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<KeyboardInputDevice>.fromOpaque(ctx).takeUnretainedValue().attach(device: device)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            Unmanaged<KeyboardInputDevice>.fromOpaque(ctx).takeUnretainedValue().detach(device: device)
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
                let me = Unmanaged<KeyboardInputDevice>.fromOpaque(ctx).takeUnretainedValue()
                let bytes = Array(UnsafeBufferPointer(start: report, count: length))
                me.handleReport(id: UInt8(reportID), bytes: bytes)
            }, ctx)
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
        // Feed the suppressor first — CGEventTap will fire microseconds later.
        markSuppressions(bytes: bytes)

        let events = parser.parse(reportID: id, bytes: bytes)
        for event in events { onEvent?(event) }
    }

    /// Tells the suppressor which (flags, keyCode) pairs to eat next.
    /// - For scancode entries: a `keyDown`/`keyUp` event with matching (flags, keyCode)
    ///   is swallowed (Ctrl+O for K1, etc.).
    /// - For modifier-only reports (K4/K5/K6): we diff the modifier byte against the
    ///   previous report and mark the virtual keycode of each modifier that toggled,
    ///   so the corresponding `flagsChanged` event gets swallowed.
    private func markSuppressions(bytes: [UInt8]) {
        guard bytes.count >= KeyboardReportParser.frameLength,
              bytes[0] == KeyboardReportParser.reportID else { return }
        let currentMod = bytes[1]
        let flags = HIDToCG.flags(forHIDModifier: currentMod)

        var scancodePresent = false
        for i in 2..<KeyboardReportParser.frameLength {
            let sc = bytes[i]
            if sc == 0 { continue }
            scancodePresent = true
            if let keyCode = HIDToCG.keyCode(forHIDUsage: sc) {
                suppressor.markPending(flags: flags, keyCode: keyCode)
            }
        }

        // Diff modifier byte. Any HID modifier bit that toggled since the last
        // report implies a flagsChanged event will fire — mark its virtual keycode.
        if !scancodePresent {
            let toggled = currentMod ^ previousModifierByte
            for (hidBit, vkey) in HIDToCG.modifierToVirtualKey {
                if toggled & hidBit != 0 {
                    suppressor.markPendingModifier(keyCode: vkey)
                }
            }
        }
        previousModifierByte = currentMod
    }
}
