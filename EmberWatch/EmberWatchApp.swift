import RelayKit
import SwiftUI

@main
struct EmberWatchApp: App {
    /// How this watch reaches its iPhone. One for the app's life.
    static let phone = WCTransport()

    @StateObject private var model = WatchModel(calls: EmberWatchApp.startingCalls())

    private static func startingCalls() -> RelayCalls {
        #if DEBUG
        if DemoCalls.isOn { return DemoCalls() }
        #endif
        return calls(for: WatchMode.resolve(credentials: WatchCredentials.load()), phone: EmberWatchApp.phone)
    }

    var body: some Scene {
        WindowGroup {
            MainPages()
                .environmentObject(model)
                .tint(WatchTheme.ember)
                .onAppear { listenForSetup() }
        }
    }
}

extension EmberWatchApp {
    /// Relay setup arrives from the iPhone (More › Apple Watch › Ember Relay).
    func listenForSetup() {
        let model = self.model
        EmberWatchApp.phone.onSetup = { setup in
            Task { @MainActor in
                switch setup {
                case .useRelay(let c):
                    try? WatchCredentials.save(c)
                    model.paired(with: calls(for: .relay(c), phone: EmberWatchApp.phone))
                case .stopUsingRelay:
                    try? WatchCredentials.save(nil)
                    model.paired(with: calls(for: .phone, phone: EmberWatchApp.phone))
                }
                await model.refresh()
            }
        }
    }
}

/// Ember's reds on black, the same values as the iPhone app's Theme.
enum WatchTheme {
    static let soot = Color.black
    static let sootRaised = Color(red: 0x14 / 255, green: 0, blue: 0)
    static let ember = Color(red: 1, green: 0, blue: 0)
    static let core = Color(red: 1, green: 0, blue: 0)
    static let coal = Color(red: 0x5C / 255, green: 0, blue: 0)
    static let ash = Color(red: 0xE0 / 255, green: 0, blue: 0)
    static let dim = Color(red: 0x90 / 255, green: 0, blue: 0)
}
