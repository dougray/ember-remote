import SwiftUI
import EmberCore

@main
struct EmberApp: App {
    @State private var model: AppModel
    @State private var screen: SecondScreenController
    @State private var home: HomeScreenController

    init() {
        let m = AppModel()
        _model = State(initialValue: m)
        _screen = State(initialValue: SecondScreenController(model: m))
        _home = State(initialValue: HomeScreenController(model: m))
    }

    var body: some Scene {
        Window("Ember", id: "main") {
            RootView()
                .tint(Theme.ember)
                .preferredColorScheme(.dark)
                .background(Theme.soot)
                .environment(model)
                .environment(screen)
                .environment(home)
                .frame(minWidth: 600, minHeight: 640)
        }
        .defaultSize(width: 640, height: 720)
        .windowStyle(.hiddenTitleBar)

        Settings {
            SettingsView()
                .environment(model)
                .tint(Theme.ember)
                .preferredColorScheme(.dark)
        }

        MenuBarExtra("Ember", systemImage: "flame") {
            MiniRemoteView().environment(model).environment(screen)
        }
        .menuBarExtraStyle(.window)
    }
}
