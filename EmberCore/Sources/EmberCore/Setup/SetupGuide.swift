/// One step of first-run setup, as shown in the app and on the support page.
public struct SetupStep: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let detail: String
    /// An SF Symbol name for the step's picture.
    public let symbol: String
}

/// First-run setup for someone who has never heard of ADB. Worded to fit
/// sticks, Cubes and TVs alike.
public enum SetupGuide {
    public static let steps: [SetupStep] = [
        SetupStep(id: "developerOptions", title: "Show Developer options",
                  detail: "On the TV, open Settings › My Fire TV › About. Select your device's name 7 times until it says you're a developer.",
                  symbol: "hand.tap"),
        SetupStep(id: "adbDebugging", title: "Turn on ADB debugging",
                  detail: "Go back to My Fire TV, open Developer options, and turn on ADB debugging.",
                  symbol: "switch.2"),
        SetupStep(id: "findTV", title: "Find your TV",
                  detail: "Ember Remote looks for your TV on this Wi-Fi. If it isn't found, find the TV's IP address under Settings › My Fire TV › About › Network and type it in.",
                  symbol: "wifi"),
        SetupStep(id: "allow", title: "Allow on the TV",
                  detail: "Your TV asks “Allow USB debugging?”. Tick “Always allow from this computer” and choose Allow.",
                  symbol: "checkmark.circle"),
    ]
}
