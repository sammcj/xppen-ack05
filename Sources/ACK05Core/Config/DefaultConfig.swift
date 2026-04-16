import Foundation

public enum DefaultConfig {
    public static func make() -> Config {
        let bindings: [Button: Action?] = [
            .b1:  .keystroke(keys: ["f14"]),
            .b2:  .keystroke(keys: ["f15"]),
            .b3:  .keystroke(keys: ["f16"]),
            .b4:  .keystroke(keys: ["f17"]),
            .b5:  .keystroke(keys: ["f18"]),
            .b6:  .keystroke(keys: ["f19"]),
            .b7:  .keystroke(keys: ["f20"]),
            .b8:  .keystroke(keys: ["f21"]),
            .b9:  .keystroke(keys: ["f22"]),
            .b10: .keystroke(keys: ["f23"]),
            .dialCW:  .scroll(direction: .up,   amount: 3),
            .dialCCW: .scroll(direction: .down, amount: 3),
        ]
        let defaultProfile = Profile(id: "default", name: "Default", bindings: bindings)
        return Config(version: 1,
                      activeProfileId: "default",
                      profileCycleButton: .dialClick,
                      appOverrides: [],
                      profiles: [defaultProfile])
    }
}
