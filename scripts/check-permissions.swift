#!/usr/bin/env swift
// Quick permission probe: asks TCC whether the current process
// (your terminal) has Input Monitoring + Accessibility granted.
import Foundation
import IOKit
import IOKit.hid
import ApplicationServices

func inputMonitoringStatus() -> String {
    switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
    case kIOHIDAccessTypeGranted: return "GRANTED"
    case kIOHIDAccessTypeDenied:  return "DENIED (toggle in System Settings → Privacy & Security → Input Monitoring, then QUIT and REOPEN your terminal)"
    case kIOHIDAccessTypeUnknown: return "UNKNOWN (never asked — rerunning spike will prompt)"
    default: return "unexpected value"
    }
}

func accessibilityStatus() -> String {
    AXIsProcessTrusted() ? "GRANTED" : "NOT GRANTED (System Settings → Privacy & Security → Accessibility)"
}

print("Input Monitoring:  \(inputMonitoringStatus())")
print("Accessibility:     \(accessibilityStatus())")
print("Process name:      \(ProcessInfo.processInfo.processName)")
print("Process path:      \(Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments.first ?? "?")")
print("Parent PID:        \(getppid())  (this is your terminal app — TCC rules attach to it)")
