import SwiftUI

/// Setup until there's a TV; then the tabs.
struct PhoneRoot: View {
    @Environment(AppModel.self) private var model
    @AppStorage("phoneTab") private var tab = "remote"

    var body: some View {
        content.task { LocalNetworkPermission.ask() }
    }

    @ViewBuilder private var content: some View {
        if model.current == nil {
            NavigationStack {
                ScrollView { SetupView().padding() }
                    .emberScreen()
            }
        } else {
            TabView(selection: $tab) {
                screen(RemoteTab()).tabItem { Label("Remote", systemImage: "av.remote") }.tag("remote")
                screen(LauncherView()).tabItem { Label("Apps", systemImage: "square.grid.2x2") }.tag("apps")
                screen(LiveTab()).tabItem { Label("Live", systemImage: "play.tv") }.tag("live")
                screen(ScrollView { HomeScreenView() }).tabItem { Label("Home screen", systemImage: "house") }.tag("home")
                screen(MoreTab()).tabItem { Label("More", systemImage: "ellipsis.circle") }.tag("more")
            }
            .toolbarBackground(Theme.soot, for: .tabBar)
            .toolbarBackground(.visible, for: .tabBar)
        }
    }

    private func screen(_ content: some View) -> some View {
        NavigationStack { content.emberScreen() }
    }
}

extension View {
    /// Black background, red text, the Ember logo in the navigation bar.
    func emberScreen() -> some View {
        self
            .foregroundStyle(Theme.ash)
            .background(Theme.soot)
            .scrollContentBackground(.hidden)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.soot, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Image("Logo").resizable().scaledToFit().frame(height: 40).accessibilityLabel("Ember")
                }
            }
    }
}
