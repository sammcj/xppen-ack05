import Foundation
import IOKit.hid
import ApplicationServices
import os

/// Input Monitoring and Accessibility state for the *current* process.
///
/// TCC grants are per-binary. `deploy.sh` ad-hoc signs, so every rebuild
/// changes the daemon's code hash and macOS treats it as a new program with no
/// grant. Without this check that failure is silent: device matching still
/// works, so the daemon looks connected while `IOHIDDeviceOpen` is refused and
/// no report ever arrives.
public enum Permissions {
    public enum Access: String, Codable, Sendable {
        case granted
        case denied
        /// Never asked. Requesting will show the system prompt.
        case notDetermined

        public var isGranted: Bool { self == .granted }
    }

    private static let log = Logger(subsystem: "dev.sodae.ack05", category: "Permissions")

    public static var inputMonitoring: Access {
        switch IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) {
        case kIOHIDAccessTypeGranted: return .granted
        case kIOHIDAccessTypeDenied:  return .denied
        default:                      return .notDetermined
        }
    }

    public static var accessibility: Access {
        AXIsProcessTrusted() ? .granted : .denied
    }

    /// Shows the system prompt when the user has never been asked. macOS will
    /// not re-prompt after a denial, so a `false` here means System Settings.
    @discardableResult
    public static func requestInputMonitoring() -> Bool {
        let current = inputMonitoring
        guard !current.isGranted else { return true }

        log.notice("input monitoring is \(current.rawValue, privacy: .public), requesting")
        let granted = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
        if !granted {
            log.error("""
            Input Monitoring denied. The daemon can see the remote but cannot read from it. \
            Remove the old ack05d entry in System Settings > Privacy & Security > Input Monitoring, \
            re-add \(binaryPath, privacy: .public), then run: \
            launchctl kickstart -k gui/$(id -u)/dev.sodae.ack05d
            """)
        }
        return granted
    }

    /// Prompts for Accessibility, needed to post the events actions inject.
    @discardableResult
    public static func requestAccessibility() -> Bool {
        // The CF constant is imported as a mutable global, so spell it out.
        let options = ["AXTrustedCheckOptionPrompt": true]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    public static var binaryPath: String {
        Bundle.main.executablePath ?? CommandLine.arguments.first ?? "ack05d"
    }

    /// What the user actually drags into System Settings.
    public static var bundlePath: String {
        Bundle.main.bundleURL.path
    }

    /// Deep link to the exact System Settings pane.
    public static let inputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!

    public static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
}
