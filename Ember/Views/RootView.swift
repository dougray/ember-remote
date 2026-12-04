import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case remote = "Remote", apps = "Apps", live = "Live view", screen = "Second screen", home = "Home screen", relay = "Relay", setup = "Add a TV"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .remote: "av.remote"
        case .apps: "square.grid.2x2"
        case .live: "play.tv"
        case .screen: "rectangle.on.rectangle"
        case .home: "house"
        case .relay: "applewatch.radiowaves.left.and.right"
        case .setup: "plus.circle"
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lastSection") private var lastSection = Section.remote.rawValue
    @State private var section: Section?

    var body: some View {
        NavigationSplitView {
            List(selection: $section) {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 150)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .accessibilityLabel("Ember")
                    .selectionDisabled()
                    .listRowSeparator(.hidden)
                ForEach(Section.allCases) { s in
                    Label {
                        Text(s.rawValue)
                    } icon: {
                        Image(systemName: s.symbol).foregroundStyle(Theme.ember)
                    }
                    .tag(s)
                }
                if !model.devices.isEmpty {
                    SwiftUI.Section("TVs") {
                        ForEach(model.devices) { d in
                            HStack {
                                Image(systemName: model.current?.id == d.id ? "tv.fill" : "tv")
                                    .foregroundStyle(model.current?.id == d.id ? Theme.ember : Theme.ashDim)
                                Text(d.name)
                            }
                            .contextMenu {
                                Button("Switch to this TV") { Task { await model.switchTo(d) } }
                                Button("Forget", role: .destructive) { model.forget(d) }
                            }
                            .onTapGesture(count: 2) { Task { await model.switchTo(d) } }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 190)
            .scrollContentBackground(.hidden)
            .background(Theme.soot)
            .foregroundStyle(Theme.ash)
        } detail: {
            Group {
                if section == .relay {
                    RelayView()
                } else if model.current == nil || section == .setup {
                    SetupView()
                } else if section == .apps {
                    LauncherView()
                } else if section == .live {
                    LiveView()
                } else if section == .screen {
                    SecondScreenView()
                } else if section == .home {
                    HomeScreenView()
                } else {
                    RemoteView()
                }
            }
            .apkDropZone()
        }
        .onAppear { section = Section(rawValue: lastSection) ?? .remote }
        .onChange(of: section) { _, s in if let s, s != .setup { lastSection = s.rawValue } }
        .onChange(of: model.isConnected) { _, connected in
            if connected, section == .setup { section = .remote }
        }
    }
}
