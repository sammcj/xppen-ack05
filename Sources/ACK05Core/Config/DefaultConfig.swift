import Foundation

public enum DefaultConfig {
    public static func make() -> Config {
        // macOS defines virtual keycodes only up to F20, so B8..B10 use modifier-
        // qualified F-keys (all OS-unbound) rather than F21..F23 which collide
        // with keypad digits on injection.
        let bindings: [Button: Action?] = [
            .b1:  .keystroke(keys: ["f14"]),
            .b2:  .keystroke(keys: ["f15"]),
            .b3:  .keystroke(keys: ["f16"]),
            .b4:  .keystroke(keys: ["f17"]),
            .b5:  .keystroke(keys: ["f18"]),
            .b6:  .keystroke(keys: ["f19"]),
            .b7:  .keystroke(keys: ["f20"]),
            .b8:  .keystroke(keys: ["shift", "f13"]),
            .b9:  .keystroke(keys: ["shift", "f14"]),
            .b10: .keystroke(keys: ["shift", "f15"]),
            .dialClick: .keystroke(keys: ["shift", "f16"]),
            .dialCW:  .scroll(direction: .up,   amount: 3),
            .dialCCW: .scroll(direction: .down, amount: 3),
        ]
        let defaultProfile = Profile(id: "default", name: "Default", bindings: bindings)
        // profileCycleButton stays nil so the dial click keeps its binding above.
        // Set it to .dialClick (or any button) to trade that action for cycling.
        return Config(version: 1,
                      activeProfileId: "default",
                      profileCycleButton: nil,
                      appOverrides: [],
                      profiles: [defaultProfile])
    }
}
