import EmberCore
import SwiftUI

@main
struct EmberPhoneApp: App {
    @State private var model: AppModel
    @State private var home: HomeScreenController
    private let watch: WatchBridge

    init() {
        let m = AppModel()
        _model = State(initialValue: m)
        _home = State(initialValue: HomeScreenController(model: m))
        watch = WatchBridge(model: m)
    }

    var body: some Scene {
        WindowGroup {
            PhoneRoot()
                .environment(model)
                .environment(home)
                .tint(Theme.ember)
                .preferredColorScheme(.dark)
                #if DEBUG
                // Simulator checks: `simctl launch … -EmberConnect 127.0.0.1` connects on launch
                // (the simulator doesn't take typing into fields).
                .task {
                    if let raw = UserDefaults.standard.string(forKey: "EmberConnect"),
                       let address = DeviceAddress(parsing: raw) {
                        await model.connect(address)
                    }
                }
                #endif
        }
    }
}
