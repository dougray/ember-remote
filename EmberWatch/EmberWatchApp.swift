import RelayKit
import SwiftUI

@main
struct EmberWatchApp: App {
    /// How this watch reaches its iPhone. One for the app's life.
    static let phone = WCTransport()

    @StateObject private var model = WatchModel(
        calls: calls(for: WatchMode.resolve(credentials: WatchCredentials.load()), phone: EmberWatchApp.phone))

    var body: some Scene {
        WindowGroup {
            MainPages()
                .environmentObject(model)
                .tint(WatchTheme.ember)
        }
    }
}

/// Ember's reds on black.
enum WatchTheme {
    static let ember = Color(red: 1, green: 0, blue: 0)
    static let coal = Color(red: 0x5C / 255, green: 0, blue: 0)
    static let dim = Color(red: 0x90 / 255, green: 0, blue: 0)
}
