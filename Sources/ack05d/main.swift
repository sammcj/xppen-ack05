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

let dispatcher = ActionDispatcher(config: config) { action in
    do {
        try ActionDispatcher.executor(for: action).execute()
    } catch {
        log.error("action failed: \(String(describing: action), privacy: .public): \(error.localizedDescription, privacy: .public)")
    }
}

configStore.startWatching { newConfig in
    dispatcher.reload(config: newConfig)
    log.info("dispatcher reloaded from hot config change")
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
}
device.onConnectionChange = { connected in
    let state = connected ? "connected" : "disconnected"
    log.info("device \(state, privacy: .public)")
}

do {
    try device.start()
    log.info("ack05d running — press Ctrl+C to exit")
} catch {
    log.error("device start failed: \(error.localizedDescription, privacy: .public)")
    exit(1)
}

CFRunLoopRun()
