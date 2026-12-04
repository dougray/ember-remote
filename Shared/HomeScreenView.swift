import EmberCore
import SwiftUI

/// Sets up Ember Home on the TV: rows per profile, install, takeover on/off.
@Observable @MainActor
final class HomeScreenController {
    var users: [TVUser] = []
    var selected = 0
    var status: [Int: TakeoverStatus] = [:]
    var configs: [Int: HomeConfig]
    var message: String?
    var busy = false

    @ObservationIgnored private let model: AppModel

    init(model: AppModel) {
        self.model = model
        configs = model.settings.homeConfigs
    }

    private var installer: HomeInstaller? {
        model.current.map { HomeInstaller(client: model.client, address: $0.address) }
    }

    var user: TVUser? { users.first { $0.id == selected } }

    var config: HomeConfig {
        get { configs[selected] ?? defaultConfig(for: selected) }
        set { configs[selected] = newValue; model.settings.homeConfigs = configs }
    }

    /// First time: the main profile starts with every installed app, Plex
    /// first; another profile starts empty. Neither is a kids profile until
    /// the owner says so.
    func defaultConfig(for id: Int) -> HomeConfig {
        guard id == 0 else { return HomeConfig.newProfile(apps: [], games: []) }
        let apps = model.apps.map { HomeEntry(package: $0.id, label: model.art.label(for: $0)) }
            .sorted { ($0.label == "Plex" ? 0 : 1, $0.label.lowercased()) < ($1.label == "Plex" ? 0 : 1, $1.label.lowercased()) }
        return HomeConfig.newProfile(apps: apps, games: [])
    }

    /// Whether the selected profile is a kids profile, as it will be pushed.
    var isKids: Bool {
        guard let user else { return false }
        return config.forProfile(user, among: users).kids == true
    }

    func refresh() async {
        guard let installer else { return }
        await run {
            self.users = try await installer.users()
            if !self.users.contains(where: { $0.id == self.selected }) { self.selected = self.users.first?.id ?? 0 }
            for u in self.users { self.status[u.id] = try await installer.status(user: u) }
        }
    }

    func install() async {
        guard let installer, let apk = Bundle.main.url(forResource: "EmberHome", withExtension: "apk") else {
            message = "Ember Home isn't bundled with this build of Ember."
            return
        }
        await run {
            try await installer.install(apk: apk, users: self.users)
            self.message = "Installed on every profile."
        }
        await refresh()
    }

    /// Turning it on always sends this profile's rows first, so a kids
    /// profile is never taken over without its (locked-down) rows.
    func setTakeover(_ on: Bool) async {
        guard let installer, let user else { return }
        let c = config.forProfile(user, among: users)
        await run {
            on ? try await installer.turnOn(user: user, config: c) : try await installer.disableTakeover(user: user)
        }
        await refresh()
    }

    func send() async {
        guard let installer, let user else { return }
        let c = config.forProfile(user, among: users)
        await run {
            try await installer.push(c, user: user)
            self.message = "Sent. The TV shows it the next time Home opens."
        }
    }

    /// The PIN a kids screen asks before switching profiles.
    func setPin(_ pin: String) async {
        guard let installer, let user else { return }
        await run {
            try await installer.setProfilePin(pin, user: user)
            self.message = "PIN set. \(user.name)'s screen asks for it before switching profiles."
        }
    }

    private func run(_ work: () async throws -> Void) async {
        busy = true
        defer { busy = false }
        do { try await work() } catch { message = AppModel.message(for: error) }
    }
}

struct HomeScreenView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeScreenController.self) private var home
    @State private var adding: AddTarget?
    @State private var pin = ""

    enum AddTarget: Identifiable { case apps, games; var id: Self { self } }

    var body: some View {
        @Bindable var home = home
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Home screen").font(.title2.weight(.semibold))
                Text("A clean home screen for the TV, with no ads. Press Home on the remote to see it.")
                    .foregroundStyle(Theme.ashDim)
                if home.users.count > 1 {
                    Picker("Profile", selection: $home.selected) {
                        ForEach(home.users, id: \.id) { u in Text(u.id == 0 ? "Main" : u.name).tag(u.id) }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 260)
                }
                takeoverRow
                Picker("Colour", selection: Binding(
                    get: { home.config.accent ?? "red" },
                    set: { v in var c = home.config; c.accent = v == "red" ? nil : v; home.config = c })) {
                    Text("Red").tag("red")
                    Text("Blue").tag("blue")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 200)
                list("TV apps", keyPath: \.apps, target: .apps)
                list("Games", keyPath: \.games, target: .games)
                if let u = home.user, u.id != 0 {
                    Toggle("Kids profile (PIN to leave)", isOn: Binding(
                        get: { home.isKids },
                        set: { on in var c = home.config; c.kids = on; home.config = c }))
                }
                if home.isKids {
                    Text("The kids profile shows only these apps, and only if they're installed for it. No inputs, settings or other apps.")
                        .font(.caption).foregroundStyle(Theme.ashDim)
                }
                if home.isKids {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Switching profiles").font(.headline)
                        Text("This screen's Profiles row asks for this PIN before switching. It's sent to the TV, never saved here.")
                            .font(.caption).foregroundStyle(Theme.ashDim)
                        HStack {
                            SecureField("4 to 8 digits", text: $pin).frame(maxWidth: 160)
                            Button("Set PIN") { Task { await home.setPin(pin); pin = "" } }
                                .disabled(pin.wholeMatch(of: /[0-9]{4,8}/) == nil)
                        }
                    }
                }
                HStack {
                    Button("Send to TV") { Task { await home.send() } }.keyboardShortcut(.defaultAction)
                    if home.busy { ProgressView().controlSize(.small) }
                    if let m = home.message { Text(m).foregroundStyle(Theme.core) }
                }
            }
            .padding(28)
        }
        .foregroundStyle(Theme.ash)
        .background(Theme.soot)
        .task { if model.apps.isEmpty { await model.refreshApps() }; await home.refresh() }
        .sheet(item: $adding) { target in AddAppSheet(target: target) }
    }

    @ViewBuilder private var takeoverRow: some View {
        let status = home.status[home.selected]
        HStack(spacing: 12) {
            switch status {
            case .notInstalled, nil:
                Text("Ember Home isn't on the TV yet.")
                Button("Install Ember Home") { Task { await home.install() } }
            case .off:
                Text("Home takeover is off").foregroundStyle(Theme.core)
                Button("Turn it back on") { Task { await home.setTakeover(true) } }
            case .on:
                Label("Home takeover is on", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.ember)
                Button("Turn it off") { Task { await home.setTakeover(false) } }.buttonStyle(.borderless)
            }
        }
    }

    private func list(_ title: String, keyPath: WritableKeyPath<HomeConfig, [HomeEntry]>, target: AddTarget) -> some View {
        @Bindable var home = home
        let items = home.config[keyPath: keyPath]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Add…") { adding = target }.buttonStyle(.borderless)
            }
            if items.isEmpty { Text("Nothing yet.").foregroundStyle(Theme.ashDim) }
            ForEach(Array(items.enumerated()), id: \.element) { i, e in
                HStack {
                    Text(e.label)
                    if !model.apps.contains(where: { $0.id == e.package }) {
                        Text("not installed").font(.caption).foregroundStyle(Theme.ashDim)
                    }
                    Spacer()
                    Button { move(keyPath, i, -1) } label: { Image(systemName: "chevron.up") }.disabled(i == 0)
                    Button { move(keyPath, i, 1) } label: { Image(systemName: "chevron.down") }.disabled(i == items.count - 1)
                    Button { home.config[keyPath: keyPath].remove(at: i) } label: { Image(systemName: "xmark") }
                }
                .buttonStyle(.borderless)
                .padding(.vertical, 4).padding(.horizontal, 10)
                .background(Theme.sootRaised, in: RoundedRectangle(cornerRadius: 6))
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
    }

    private func move(_ keyPath: WritableKeyPath<HomeConfig, [HomeEntry]>, _ i: Int, _ by: Int) {
        var c = home.config
        c[keyPath: keyPath].swapAt(i, i + by)
        home.config = c
    }
}

/// Pick an installed app, or add one that isn't installed yet by name and package.
struct AddAppSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeScreenController.self) private var home
    @Environment(\.dismiss) private var dismiss
    let target: HomeScreenView.AddTarget
    @State private var name = ""
    @State private var package = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(target == .apps ? "Add a TV app" : "Add a game").font(.headline)
            List(model.apps.filter { app in !home.config.apps.contains { $0.package == app.id } && !home.config.games.contains { $0.package == app.id } }) { app in
                Button(model.art.label(for: app)) { add(HomeEntry(package: app.id, label: model.art.label(for: app))) }
                    .buttonStyle(.borderless)
            }
            .frame(minHeight: 220)
            Divider()
            Text("Not installed yet?").font(.subheadline)
            HStack {
                TextField("Name", text: $name)
                TextField("Package, like com.example.app", text: $package)
                Button("Add") { add(HomeEntry(package: package.trimmingCharacters(in: .whitespaces), label: name)) }
                    .disabled(name.isEmpty || !package.contains("."))
            }
            HStack { Spacer(); Button("Done") { dismiss() } }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func add(_ e: HomeEntry) {
        var c = home.config
        if target == .apps { c.apps.append(e) } else { c.games.append(e) }
        home.config = c
    }
}
