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
        lastPressedAt: lastPressed?.1
    )
}

var connectedState = false
statusWriter.update(with: currentStatus(connected: false))
statusWriter.startHeartbeat()

let appWatcher = AppWatcher()
appWatcher.onChange = { bundleID in
    resolver.setFrontmostBundle(bundleID)
    log.debug("frontmost app: \(bundleID ?? "nil", privacy: .public)")
    statusWriter.update(with: currentStatus(connected: connectedState))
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
    dispatcher.reload(config: newConfig)
    log.info("dispatcher reloaded from hot config change")
    statusWriter.update(with: currentStatus(connected: connectedState))
}

let suppressor = KeystrokeSuppressor()
do {
    try suppressor.start()
} catch {
    log.error("suppressor start failed: \(error.localizedDescription, privacy: .public) (grant Accessibility)")
    exit(1)
}

let device = KeyboardInputDevice(suppressor: suppressor)
device.onEvent = { event in
    log.debug("event \(String(describing: event.button), privacy: .public) \(String(describing: event.kind), privacy: .public)")
    dispatcher.handle(event: event)
    if event.kind == .pressed || event.kind == .pulse {
        lastPressed = (event.button, Date())
        statusWriter.update(with: currentStatus(connected: connectedState))
    }
}
device.onConnectionChange = { connected in
    connectedState = connected
    let state = connected ? "connected" : "disconnected"
    log.info("device \(state, privacy: .public)")
    statusWriter.update(with: currentStatus(connected: connected))
}

do {
    try device.start()
    log.info("ack05d running — press Ctrl+C to exit")
} catch {
    log.error("device start failed: \(error.localizedDescription, privacy: .public)")
    exit(1)
}

CFRunLoopRun()
