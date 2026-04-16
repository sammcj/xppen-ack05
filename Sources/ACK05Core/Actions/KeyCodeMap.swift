import Foundation
import CoreGraphics

public enum KeyCodeMap {
    public struct Partition {
        public var modifiers: [CGEventFlags]
        public var keys: [CGKeyCode]
    }

    private static let letters: [String: CGKeyCode] = [
        "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05,
        "z": 0x06, "x": 0x07, "c": 0x08, "v": 0x09,
        "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E, "r": 0x0F,
        "y": 0x10, "t": 0x11,
        "o": 0x1F, "u": 0x20, "i": 0x22, "p": 0x23,
        "l": 0x25, "j": 0x26, "k": 0x28,
        "n": 0x2D, "m": 0x2E,
    ]

    private static let digits: [String: CGKeyCode] = [
        "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17,
        "6": 0x16, "7": 0x1A, "8": 0x1C, "9": 0x19, "0": 0x1D,
    ]

    private static let named: [String: CGKeyCode] = [
        "return": 0x24, "enter": 0x24,
        "tab": 0x30, "space": 0x31,
        "delete": 0x33, "backspace": 0x33,
        "escape": 0x35, "esc": 0x35,
        "forwarddelete": 0x75,
        "home": 0x73, "end": 0x77,
        "pageup": 0x74, "pagedown": 0x79,
        "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
        "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76,
        "f5": 0x60, "f6": 0x61, "f7": 0x62, "f8": 0x64,
        "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F,
        "f13": 0x69, "f14": 0x6B, "f15": 0x71,
        "f16": 0x6A, "f17": 0x40, "f18": 0x4F, "f19": 0x50,
        "f20": 0x5A,
        // F21-F24 intentionally omitted: HIToolbox/Events.h defines no virtual
        // keycodes above F20. Previous guesses (0x5B..0x5E) collided with keypad
        // digits 8, 9 and the Czech-layout "<" key. Use modifier+F-key combos
        // instead (e.g. shift+f13).
        "minus": 0x1B, "-": 0x1B,
        "equal": 0x18, "=": 0x18,
        "[": 0x21, "]": 0x1E,
        "\\": 0x2A, "/": 0x2C, ";": 0x29, "'": 0x27, ",": 0x2B, ".": 0x2F,
    ]

    private static let modifiers: [String: CGEventFlags] = [
        "cmd": .maskCommand, "command": .maskCommand,
        "shift": .maskShift,
        "alt": .maskAlternate, "option": .maskAlternate, "opt": .maskAlternate,
        "ctrl": .maskControl, "control": .maskControl,
        "fn": .maskSecondaryFn,
    ]

    public static func keyCode(for name: String) -> CGKeyCode? {
        let k = name.lowercased()
        if let c = letters[k] { return c }
        if let c = digits[k] { return c }
        if let c = named[k] { return c }
        return nil
    }

    public static func modifierFlag(for name: String) -> CGEventFlags? {
        modifiers[name.lowercased()]
    }

    public static func partition(_ names: [String]) -> Partition {
        var mods: [CGEventFlags] = []
        var keys: [CGKeyCode] = []
        for n in names {
            if let m = modifierFlag(for: n) { mods.append(m); continue }
            if let k = keyCode(for: n) { keys.append(k); continue }
        }
        return Partition(modifiers: mods, keys: keys)
    }
}
