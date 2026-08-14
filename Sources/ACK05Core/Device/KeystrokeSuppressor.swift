import Foundation
import CoreGraphics
import os

/// `IOHIDManager` lets us *read* ACK05 reports, but macOS *also* delivers those same
/// events to the focused app as keystrokes. `KeystrokeSuppressor` solves that by running
/// a `CGEventTap` that swallows a specific `(modifier, keyCode)` combination shortly
/// after it was seen via the HID reader.
///
/// Usage:
/// 1. Call `start()` once at daemon launch.
/// 2. Whenever `KeyboardInputDevice` parses a new press/release, call `markPending(...)`
///    with the `CGEventFlags` and `CGKeyCode` that will appear in the tap callback.
/// 3. The tap consumes (returns `nil` from) matching events for up to `ttl` seconds.
public final class KeystrokeSuppressor {
    public static let defaultTTL: TimeInterval = 0.05

    private struct Entry {
        let flags: CGEventFlags
        let keyCode: CGKeyCode
        let expiresAt: Date
    }

    /// Modifier-only entries match on keyCode alone because `flagsChanged` events
    /// don't carry a consistent `.flags` value — the event's flags reflect the
    /// post-change state (e.g. 0 on release).
    private struct ModifierEntry {
        let keyCode: CGKeyCode
        let expiresAt: Date
    }

    /// Only these flag bits are considered when matching — the tap events carry
    /// extras like `kCGEventFlagMaskNonCoalesced` that HID reports don't express.
    private static let meaningfulMask: CGEventFlags = [
        .maskControl, .maskShift, .maskAlternate, .maskCommand, .maskSecondaryFn,
    ]

    private let lock = NSLock()
    private var entries: [Entry] = []
    private var modifierEntries: [ModifierEntry] = []
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "Suppressor")

    public init() {}

    public enum StartError: Error { case tapCreationFailed }

    public func start() throws {
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
                             | (1 << CGEventType.keyUp.rawValue)
                             | (1 << CGEventType.flagsChanged.rawValue)
                             | (1 << CGEventType.scrollWheel.rawValue)

        let opaqueSelf = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, info in
                guard let info else { return Unmanaged.passUnretained(event) }
                let me = Unmanaged<KeystrokeSuppressor>.fromOpaque(info).takeUnretainedValue()
                return me.handle(type: type, event: event)
            },
            userInfo: opaqueSelf
        ) else {
            throw StartError.tapCreationFailed
        }

        self.tap = tap
        self.runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        if let source = self.runLoopSource {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        log.info("suppressor tap enabled")
    }

    public func markPending(flags: CGEventFlags, keyCode: CGKeyCode, ttl: TimeInterval = defaultTTL) {
        lock.lock(); defer { lock.unlock() }
        entries.append(Entry(flags: flags.intersection(Self.meaningfulMask),
                             keyCode: keyCode,
                             expiresAt: Date().addingTimeInterval(ttl)))
    }

    /// Queue a modifier-only suppression: the next `flagsChanged` event with a
    /// matching keyCode (e.g. 0x3B for Ctrl) will be swallowed. Flags are ignored
    /// because `flagsChanged` events carry the post-transition state.
    public func markPendingModifier(keyCode: CGKeyCode, ttl: TimeInterval = defaultTTL) {
        lock.lock(); defer { lock.unlock() }
        modifierEntries.append(ModifierEntry(keyCode: keyCode,
                                             expiresAt: Date().addingTimeInterval(ttl)))
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Re-enable tap if macOS disabled it (can happen under heavy load or timeout)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown || type == .keyUp || type == .flagsChanged || type == .scrollWheel else {
            return Unmanaged.passUnretained(event)
        }

        if InjectedEventMarker.isOurs(event) {
            return Unmanaged.passUnretained(event)
        }

        if type == .scrollWheel {
            // Dial CW/CCW arrive as Ctrl+Keypad+/- key events, not scrollWheel; we pass scrollWheel through.
            return Unmanaged.passUnretained(event)
        }

        let keyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags.intersection(Self.meaningfulMask)

        lock.lock()
        let now = Date()
        entries.removeAll { $0.expiresAt < now }
        modifierEntries.removeAll { $0.expiresAt < now }

        if type == .flagsChanged {
            if let i = modifierEntries.firstIndex(where: { $0.keyCode == keyCode }) {
                modifierEntries.remove(at: i)
                lock.unlock()
                return nil   // swallow modifier press/release
            }
        } else {
            if let i = entries.firstIndex(where: { $0.flags == flags && $0.keyCode == keyCode }) {
                entries.remove(at: i)
                lock.unlock()
                return nil   // swallow keyDown/keyUp
            }
        }
        lock.unlock()
        return Unmanaged.passUnretained(event)
    }
}

/// Bridges HID usage codes to macOS virtual-key codes and HID modifier bytes to
/// `CGEventFlags`. Kept separate from `KeyCodeMap` (which is for user-facing key
/// names in action configs) because HID scancodes use different numbering.
public enum HIDToCG {
    /// Subset of USB HID keyboard page → macOS virtual keycode. Extend as needed.
    public static func keyCode(forHIDUsage usage: UInt8) -> CGKeyCode? {
        switch usage {
        case 0x04: return 0x00   // a
        case 0x05: return 0x0B   // b
        case 0x06: return 0x08   // c
        case 0x07: return 0x02   // d
        case 0x08: return 0x0E   // e
        case 0x09: return 0x03   // f
        case 0x0A: return 0x05   // g
        case 0x0B: return 0x04   // h
        case 0x0C: return 0x22   // i
        case 0x0D: return 0x26   // j
        case 0x0E: return 0x28   // k
        case 0x0F: return 0x25   // l
        case 0x10: return 0x2E   // m
        case 0x11: return 0x2D   // n
        case 0x12: return 0x1F   // o
        case 0x13: return 0x23   // p
        case 0x14: return 0x0C   // q
        case 0x15: return 0x0F   // r
        case 0x16: return 0x01   // s
        case 0x17: return 0x11   // t
        case 0x18: return 0x20   // u
        case 0x19: return 0x09   // v
        case 0x1A: return 0x0D   // w
        case 0x1B: return 0x07   // x
        case 0x1C: return 0x10   // y
        case 0x1D: return 0x06   // z
        case 0x2C: return 0x31   // space
        case 0x3A: return 0x7A   // F1
        case 0x3B: return 0x78   // F2
        case 0x3C: return 0x63   // F3
        case 0x3D: return 0x76   // F4
        case 0x3E: return 0x60   // F5
        case 0x3F: return 0x61   // F6
        case 0x40: return 0x62   // F7
        case 0x41: return 0x64   // F8
        case 0x42: return 0x65   // F9
        case 0x43: return 0x6D   // F10
        case 0x44: return 0x67   // F11
        case 0x45: return 0x6F   // F12
        case 0x56: return 0x4E   // Keypad -
        case 0x57: return 0x45   // Keypad +
        default: return nil
        }
    }

    /// HID modifier byte (Report ID 0x06 byte[1]) → CGEventFlags, mapping right-hand
    /// variants onto the same CG flag as their left counterparts (macOS tap events
    /// don't normally distinguish).
    public static func flags(forHIDModifier byte: UInt8) -> CGEventFlags {
        var flags = CGEventFlags()
        if byte & 0x11 != 0 { flags.insert(.maskControl) }     // L-Ctrl | R-Ctrl
        if byte & 0x22 != 0 { flags.insert(.maskShift) }       // L-Shift | R-Shift
        if byte & 0x44 != 0 { flags.insert(.maskAlternate) }   // L-Alt | R-Alt
        if byte & 0x88 != 0 { flags.insert(.maskCommand) }     // L-GUI | R-GUI
        return flags
    }

    /// HID modifier bit → left-hand modifier macOS virtual keycode. Used to predict
    /// which `flagsChanged` event will fire when a modifier-only HID report arrives.
    public static let modifierToVirtualKey: [(hidBit: UInt8, vkey: CGKeyCode)] = [
        (0x11, 0x3B),  // Ctrl (L or R)
        (0x22, 0x38),  // Shift
        (0x44, 0x3A),  // Option/Alt
        (0x88, 0x37),  // Cmd
    ]
}
