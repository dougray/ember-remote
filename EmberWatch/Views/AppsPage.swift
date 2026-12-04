import RelayKit
import SwiftUI

/// Page 3: the TV's Ember Home tiles. Tap one to open it on the TV.
struct AppsPage: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        ScrollView {
            Text("MY APPS").font(.caption2.weight(.semibold)).foregroundStyle(WatchTheme.ember)
            if let apps = model.currentTV?.apps, !apps.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                    ForEach(apps, id: \.package) { app in
                        Button {
                            Task { await model.open(app) }
                        } label: {
                            Text(app.label)
                                .font(.caption2)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .foregroundStyle(.white)
                                .background(WatchTheme.coal, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WatchTheme.ember))
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else {
                Text("No apps yet. Pin apps in Ember Remote on your iPhone.")
                    .font(.footnote).foregroundStyle(WatchTheme.dim).multilineTextAlignment(.center)
            }
            NavigationLink {
                SettingsView()
            } label: {
                Image(systemName: "gearshape").foregroundStyle(WatchTheme.dim)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .padding(.top, 6)
        }
    }
}
