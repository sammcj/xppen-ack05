import Foundation
import AppKit

/// Tracks the bundle-ID of the current frontmost application and invokes
/// `onChange` whenever it changes. Backed by `NSWorkspace`'s activation
/// notification; no polling.
/// `@unchecked Sendable`: created and used from the main thread, and the
/// notification observer is registered on the main queue.
public final class AppWatcher: @unchecked Sendable {
    public typealias ChangeHandler = @Sendable (String?) -> Void

    public private(set) var currentBundleID: String?
    public var onChange: ChangeHandler?

    private var observer: NSObjectProtocol?

    public init() {}

    deinit { stop() }

    public func start() {
        currentBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let center = NSWorkspace.shared.notificationCenter
        observer = center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let newID = app?.bundleIdentifier
            if newID != self.currentBundleID {
                self.currentBundleID = newID
                self.onChange?(newID)
            }
        }
        onChange?(currentBundleID)  // initial fire
    }

    public func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }
}
