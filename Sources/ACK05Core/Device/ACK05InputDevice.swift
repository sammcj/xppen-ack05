import Foundation
import os

/// Runs both input paths and decides which one's events count.
///
/// - USB exposes the vendor collection (`0xFF0A`). It gets switched to bitmask
///   mode, which reports all 11 buttons and silences the scancodes.
/// - Bluetooth does not publish that collection, so the keyboard path with its
///   `KeystrokeSuppressor` is the only option, at 10 buttons and no dial click.
///
/// Both run concurrently because the transport can change under us. Only the
/// vendor path dispatches while it is attached; the keyboard path stays live so
/// its suppressor keeps eating the scancodes the device emits before the mode
/// switch lands, and so Bluetooth works the moment USB goes away.
public final class ACK05InputDevice {
    public enum Path: String, Codable, Sendable {
        case vendorBitmask
        case keyboardScancode
        case none

        /// The keyboard path cannot see the dial click at all.
        public var supportsDialClick: Bool { self == .vendorBitmask }

        public var displayName: String {
            switch self {
            case .vendorBitmask:    return "USB (bitmask, 11 buttons)"
            case .keyboardScancode: return "Bluetooth (scancode, 10 buttons)"
            case .none:             return "Not connected"
            }
        }
    }

    public typealias EventHandler = (ButtonEvent) -> Void
    public typealias ConnectionHandler = (Bool) -> Void
    public typealias PathHandler = (Path) -> Void

    private let vendor = VendorInputDevice()
    private let suppressor: KeystrokeSuppressor
    private let keyboard: KeyboardInputDevice
    private let log = Logger(subsystem: "dev.sodae.ack05", category: "Input")

    private var vendorAttached = false
    private var keyboardAttached = false

    public var onEvent: EventHandler?
    public var onConnectionChange: ConnectionHandler?
    public var onPathChange: PathHandler?

    public private(set) var activePath: Path = .none {
        didSet {
            guard activePath != oldValue else { return }
            log.info("input path: \(self.activePath.rawValue, privacy: .public)")
            onPathChange?(activePath)
        }
    }

    public var isConnected: Bool { vendorAttached || keyboardAttached }

    public init() {
        self.suppressor = KeystrokeSuppressor()
        self.keyboard = KeyboardInputDevice(suppressor: suppressor)
    }

    public enum StartError: Error {
        case bothPathsFailed(vendor: Error, keyboard: Error)
    }

    /// Throws only if neither path can start. A single failure is expected and
    /// normal: on Bluetooth there is no vendor collection to open.
    public func start() throws {
        vendor.onEvent = { [weak self] event in self?.onEvent?(event) }
        vendor.onConnectionChange = { [weak self] connected in
            guard let self else { return }
            self.vendorAttached = connected
            self.updatePath()
        }

        keyboard.onEvent = { [weak self] event in
            guard let self, !self.vendorAttached else { return }
            self.onEvent?(event)
        }
        keyboard.onConnectionChange = { [weak self] connected in
            guard let self else { return }
            self.keyboardAttached = connected
            self.updatePath()
        }

        // Not fatal: injection needs Accessibility anyway, but if the tap cannot
        // start the vendor path is still fully usable.
        do {
            try suppressor.start()
        } catch {
            log.error("suppressor start failed: \(error.localizedDescription, privacy: .public) — Bluetooth path will leak keystrokes")
        }

        var vendorError: Error?
        var keyboardError: Error?
        do { try vendor.start() } catch { vendorError = error }
        do { try keyboard.start() } catch { keyboardError = error }

        if let vendorError, let keyboardError {
            throw StartError.bothPathsFailed(vendor: vendorError, keyboard: keyboardError)
        }
    }

    private func updatePath() {
        let wasConnected = activePath != .none
        activePath = vendorAttached ? .vendorBitmask : (keyboardAttached ? .keyboardScancode : .none)
        let nowConnected = activePath != .none
        if wasConnected != nowConnected {
            onConnectionChange?(nowConnected)
        }
    }
}
