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
                screen(RemoteTab()).tag("remote")
                screen(LauncherView()).tag("apps")
                screen(LiveTab()).tag("live")
                screen(ScrollView { HomeScreenView() }).tag("home")
                screen(MoreTab()).tag("more")
            }
            .toolbar(.hidden, for: .tabBar)
            // Ember's own tab bar: the system one is a grey glass panel that ignores the app's colours.
            .safeAreaInset(edge: .bottom, spacing: 0) { EmberTabBar(tab: $tab) }
        }
    }

    private func screen(_ content: some View) -> some View {
        // Hidden on each tab's own content: hiding it only on the TabView
        // left the system bar's grey backing showing under Ember's bar.
        NavigationStack { content.emberScreen() }
            .toolbar(.hidden, for: .tabBar)
    }
}

/// Black bar, red icons; the current tab is a solid red pill with black
/// markings, like the remote's buttons and the watch.
struct EmberTabBar: View {
    @Binding var tab: String

    static let items: [(id: String, title: String, symbol: String)] = [
        ("remote", "Remote", "av.remote"), ("apps", "Apps", "square.grid.2x2"), ("live", "Live", "play.tv"),
        ("home", "Home screen", "house"), ("more", "More", "ellipsis.circle"),
    ]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Self.items, id: \.id) { item in
                let on = tab == item.id
                Button {
                    Haptics.tap()
                    withAnimation(.easeInOut(duration: 0.2)) { tab = item.id }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol).font(.system(size: 19, weight: .semibold))
                        Text(item.title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(on ? Color.black : Theme.ember)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(on ? Theme.ember : Color.clear, in: RoundedRectangle(cornerRadius: 14))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 2)
        // Black down through the home-indicator strip, so nothing scrolls into view below the bar.
        .background(Color.black.ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .top) { Rectangle().fill(Theme.ember.opacity(0.5)).frame(height: 1) })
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
