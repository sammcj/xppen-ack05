import Foundation
import ACK05Core
import os

let log = Logger(subsystem: "dev.sodae.ack05", category: "main")

let configStore = ConfigStore(path: ConfigStore.defaultPath)
let config: Config
do {
    config = try configStore.load()
    log.info("loaded config with \(config.profiles.count) profiles, active=\(config.activeProfileId, privacy: .public)")
} catch {
    log.error("failed to load config: \(error.localizedDescription, privacy: .public)")
    exit(1)
}

let resolver = ProfileResolver(config: config)
let statusWriter = StatusWriter()

var lastPressed: (Button, Date)? = nil
var activePath: ACK05InputDevice.Path = .none

@MainActor
func currentStatus(connected: Bool, lastError: String? = nil) -> StatusPayload {
    let active = resolver.currentProfile()
    return StatusPayload(
        generatedAt: Date(),
        daemonPID: ProcessInfo.processInfo.processIdentifier,
        connected: connected,
        activeProfileID: active?.id ?? "",
        activeProfileName: active?.name ?? "",
        manualOverrideActive: resolver.isManualOverrideActive,
        frontmostBundleID: nil,
        profiles: config.profiles.map { .init(id: $0.id, name: $0.name) },
        lastError: lastError,
        lastPressedButton: lastPressed?.0,
        lastPressedAt: lastPressed?.1,
        inputPath: activePath,
        inputMonitoring: Permissions.inputMonitoring,
        accessibility: Permissions.accessibility
    )
}

// Prompts when the user has never been asked. After a denial macOS will not
// re-prompt, and launchd-spawned agents get no prompt at all, so the UI
// surfaces it instead and this just records the state.
let hadInputMonitoringAtLaunch = Permissions.requestInputMonitoring()
let hadAccessibilityAtLaunch = Permissions.accessibility.isGranted
if !hadAccessibilityAtLaunch {
    log.error("""
    Accessibility not granted. On the Bluetooth path the device's own keystrokes \
    cannot be suppressed, so they reach the focused app on top of your bindings. \
    Add \(Permissions.bundlePath, privacy: .public) under \
    System Settings > Privacy & Security > Accessibility.
    """)
}

var connectedState = false
statusWriter.update(with: currentStatus(connected: false))
statusWriter.startHeartbeat()

// A TCC grant does not reach a process that is already running, and the answer
// is cached for our lifetime, so polling `IOHIDCheckAccess` can never observe
// the change: it keeps returning the denied result it cached at launch. The
// only way to find out is to be a new process, so restart periodically while
// unauthorised and let the fresh process discover the grant.
//
// Non-zero exit: the agent's KeepAlive is SuccessfulExit=false, so exiting
// cleanly would stop the daemon for good instead of restarting it. launchd's
// ThrottleInterval of 10 s paces the retries.
if !hadInputMonitoringAtLaunch || !hadAccessibilityAtLaunch {
    let retry = DispatchSource.makeTimerSource(queue: .main)
    retry.schedule(deadline: .now() + 30, repeating: 30, leeway: .seconds(5))
    retry.setEventHandler {
        log.notice("permissions still incomplete, restarting to re-check")
        retry.cancel()
        exit(70)
    }
    retry.resume()
}

// Every callback below is delivered on the main runloop: `AppWatcher` and
// `ConfigStore` register on `.main`, and both HID readers schedule on
// `CFRunLoopGetMain()`. Hence `assumeIsolated` rather than a hop.
let appWatcher = AppWatcher()
appWatcher.onChange = { bundleID in
    MainActor.assumeIsolated {
        resolver.setFrontmostBundle(bundleID)
        log.debug("frontmost app: \(bundleID ?? "nil", privacy: .public)")
        statusWriter.update(with: currentStatus(connected: connectedState))
    }
}
appWatcher.start()

let dispatcher = ActionDispatcher(resolver: resolver) { action in
    do {
        try ActionDispatcher.executor(for: action).execute()
    } catch {
        log.error("action failed: \(String(describing: action), privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
}

configStore.startWatching { newConfig in
    MainActor.assumeIsolated {
        dispatcher.reload(config: newConfig)
        log.info("dispatcher reloaded from hot config change")
        statusWriter.update(with: currentStatus(connected: connectedState))
    }
}

let device = ACK05InputDevice()
device.onEvent = { event in
    MainActor.assumeIsolated {
        log.debug("event \(String(describing: event.button), privacy: .public) \(String(describing: event.kind), privacy: .public)")
        dispatcher.handle(event: event)
        if event.kind == .pressed || event.kind == .pulse {
            lastPressed = (event.button, Date())
            statusWriter.update(with: currentStatus(connected: connectedState))
        }
    }
}
device.onConnectionChange = { connected in
    MainActor.assumeIsolated {
        connectedState = connected
        let state = connected ? "connected" : "disconnected"
        log.info("device \(state, privacy: .public)")
        statusWriter.update(with: currentStatus(connected: connected))
    }
}
device.onPathChange = { path in
    MainActor.assumeIsolated {
        activePath = path
        if path == .keyboardScancode {
            log.notice("Bluetooth path: dial click (K11) unavailable, connect over USB for all 11 buttons")
        }
        statusWriter.update(with: currentStatus(connected: connectedState))
    }
}

do {
    try device.start()
    log.info("ack05d running — press Ctrl+C to exit")
} catch {
    log.error("device start failed: \(error.localizedDescription, privacy: .public)")
    exit(1)
}

CFRunLoopRun()
