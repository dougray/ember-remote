import SwiftUI
import EmberCore

/// Pinned apps first, then everything else. Opening an app never presses
/// keys; if a PIN prompt comes up, the banner says so and Ember stops.
struct LauncherView: View {
    @Environment(AppModel.self) private var model
    @State private var opening: String?
    @State private var pins: [String] = []

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StatusBanner()
                if model.apps.isEmpty {
                    switch model.appsState {
                    case .failed:
                        HStack {
                            Text("Couldn't read the TV's apps.").foregroundStyle(Theme.ashDim)
                            Button("Try again") { Task { await model.refreshApps() } }
                        }
                    case .loading:
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Reading apps from the TV…").foregroundStyle(Theme.ashDim)
                        }
                    case .idle:
                        Text("No apps found.").foregroundStyle(Theme.ashDim)
                    }
                } else {
                    let pinned = model.apps.filter { pins.contains($0.id) }
                    if !pinned.isEmpty {
                        Text("Pinned").font(.headline)
                        grid(pinned)
                    }
                    Text("All apps").font(.headline)
                    grid(model.apps.filter { !pins.contains($0.id) })
                }
            }
            .padding(24)
        }
        #if os(iOS)
        // In the page, not the navigation bar: iOS draws a grey glass circle behind bar buttons.
        .overlay(alignment: .topTrailing) {
            Button { Task { await model.refreshApps() } } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(Color.black)
                    .frame(width: 36, height: 36)
                    .background(Theme.ember, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh")
            .padding(.top, 14)
            .padding(.trailing, 20)
        }
        #endif
        .foregroundStyle(Theme.ash)
        .background(Theme.soot)
        .toolbar {
            #if os(macOS)
            Button { Task { await model.refreshApps() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
            #endif
        }
        .onAppear { pins = model.settings.pinnedApps }
        .task { if model.apps.isEmpty && model.appsState != .loading { await model.refreshApps() } }
    }

    private func grid(_ apps: [TVApp]) -> some View {
        let sorted = apps.sorted {
            model.art.label(for: $0).localizedCaseInsensitiveCompare(model.art.label(for: $1)) == .orderedAscending
        }
        return LazyVGrid(columns: columns, spacing: 14) {
            ForEach(sorted) { app in
                Button { open(app) } label: {
                    AppTile(app: app, label: model.art.label(for: app), image: model.art.images[app.id],
                            isBanner: model.art.art[app.id]?.isBanner ?? false,
                            pinned: pins.contains(app.id), opening: opening == app.id)
                }
                .buttonStyle(PressStyle())
                .disabled(opening != nil)
                .help("Open \(model.art.label(for: app)) on the TV")
                .contextMenu {
                    Button(pins.contains(app.id) ? "Unpin" : "Pin") {
                        model.togglePin(app.id)
                        pins = model.settings.pinnedApps
                    }
                }
            }
        }
    }

    private func open(_ app: TVApp) {
        opening = app.id
        Task {
            await model.launch(app.id)
            opening = nil
        }
    }
}

/// One app: its picture (a TV banner or an icon) recoloured red and black,
/// with its name underneath.
struct AppTile: View {
    let app: TVApp
    let label: String
    let image: CGImage?
    let isBanner: Bool
    let pinned: Bool
    let opening: Bool

    var body: some View {
        #if os(iOS)
        // Like the watch: a solid red tile, the app's picture in a black
        // window, its name in black underneath.
        VStack(spacing: 6) {
            picture
                .clipShape(RoundedRectangle(cornerRadius: 8))
            Text(label)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(Color.black)
        }
        .padding(6)
        .background(Theme.ember, in: RoundedRectangle(cornerRadius: 12))
        #else
        VStack(spacing: 8) {
            picture
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.ember.opacity(0.35)))
            Text(label)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(Theme.ash)
        }
        #endif
    }

    private var picture: some View {
        ZStack {
            Rectangle().fill(Color.black)
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: isBanner ? .fill : .fit)
                    .padding(isBanner ? 0 : 14)
            } else {
                Text(String(label.prefix(1)).uppercased())
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.ember)
            }
            if opening { Color.black.opacity(0.6); ProgressView().controlSize(.small) }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .overlay(alignment: .topTrailing) {
            if pinned {
                Image(systemName: "pin.fill").font(.caption).foregroundStyle(Theme.core).padding(6)
            }
        }
    }
}
