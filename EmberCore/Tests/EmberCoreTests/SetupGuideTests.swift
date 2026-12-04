import Testing
@testable import EmberCore

struct SetupGuideTests {
    @Test func stepsInOrder() {
        #expect(SetupGuide.steps.map(\.id) == ["developerOptions", "adbDebugging", "findTV", "allow"])
    }

    /// Setup is for strangers: nothing about one person's own network.
    @Test func noPersonalNetworkWords() {
        for step in SetupGuide.steps {
            for word in ["Tailscale", "tailnet", "VPN"] {
                #expect(!step.title.localizedCaseInsensitiveContains(word))
                #expect(!step.detail.localizedCaseInsensitiveContains(word))
            }
        }
    }

    @Test func firstStepExplainsDeveloperOptions() {
        #expect(SetupGuide.steps[0].detail == "On the TV, open Settings › My Fire TV › About. Select your device's name 7 times until it says you're a developer.")
    }
}
