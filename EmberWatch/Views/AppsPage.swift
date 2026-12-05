import RelayKit
import SwiftUI
import WatchKit

/// Page 3: the TV's apps as tiles with their own red-and-black artwork, like
/// the iPhone's Apps tab. Tap one to open it on the TV.
struct AppsPage: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        ScrollView {
            if let apps = model.currentTV?.apps, !apps.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 8) {
                    ForEach(apps, id: \.package) { app in
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            Task { await model.open(app) }
                        } label: {
                            tile(app)
                        }
                        .buttonStyle(WatchPressStyle())
                        .accessibilityLabel(app.label)
                    }
                }
            } else {
                Text("No apps yet. Pin apps in Ember Remote on your iPhone.")
                    .font(.footnote).foregroundStyle(WatchTheme.dim).multilineTextAlignment(.center)
            }
            NavigationLink {
                SettingsView()
            } label: {
                Image(systemName: "gearshape.2")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .frame(width: 32, height: 32)
                    .background(WatchTheme.ember, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
            .padding(.top, 6)
        }
        .task(id: model.currentTV?.id) { await model.loadArt() }
    }

    /// Solid red like the remote's buttons: the app's picture on top, its name in black below.
    private func tile(_ app: RelayApp) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return VStack(spacing: 2) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.black)
                if let data = model.art[app.package], let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "play.tv").foregroundStyle(WatchTheme.ember)
                }
            }
            .frame(height: 36)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(app.label)
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(Color.black)
        }
        .padding(4)
        .background(WatchTheme.ember, in: shape)
    }
}
