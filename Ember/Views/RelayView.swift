import SwiftUI
import RelayKit

/// Ember Relay: the always-on box that lets watches control the TVs. Here
/// the owner connects to it, adds TVs and pairs or removes watches.
@MainActor @Observable
final class RelayScreen {
    var settings = AdminSettings()
    var tvs: [RelayAdminTV] = []
    var watches: [RelayWatch] = []
    var message: String?
    var busy = false

    /// While a TV waits for "Allow USB debugging".
    var waitingForAllow: String?
    /// The open pairing code and when it stops working.
    var code: (value: String, expires: Date)?

    func connect(host: String, setupText: String) async {
        guard let parsed = AdminSettings.parseSetup(setupText) else {
            message = "Paste both lines of setup.txt from the relay."
            return
        }
        settings.host = host.trimmingCharacters(in: .whitespaces)
        settings.fingerprint = parsed.fingerprint
        do {
            try settings.setAdminToken(parsed.token)
        } catch {
            message = "Couldn't save the admin token in the Keychain."
            return
        }
        await refresh()
    }

    func disconnect() {
        try? settings.setAdminToken(nil)
        settings.fingerprint = nil
        tvs = []
        watches = []
    }

    func refresh() async {
        guard let admin = settings.admin() else { return }
        do {
            tvs = try await admin.tvs()
            watches = try await admin.watches()
            message = nil
        } catch {
            message = (error as? RelayError)?.message ?? RelayError.unreachableRelay.message
        }
    }

    func addTV(name: String, address: String, accent: String) async {
        guard let admin = settings.admin() else { return }
        busy = true
        defer { busy = false }
        do {
            let id = try await admin.addTV(name: name, address: address, accent: accent)
            waitingForAllow = id
            await refresh()
            // The relay waits up to a minute for the tap on the TV.
            for _ in 0..<30 where waitingForAllow == id {
                try await Task.sleep(for: .seconds(2))
                await refresh()
                if tvs.first(where: { $0.id == id })?.reachable == true { break }
            }
            waitingForAllow = nil
        } catch {
            waitingForAllow = nil
            message = (error as? RelayError)?.message ?? RelayError.unreachableRelay.message
        }
    }

    func removeTV(_ tv: RelayAdminTV) async {
        guard let admin = settings.admin() else { return }
        do {
            try await admin.removeTV(id: tv.id)
            await refresh()
        } catch {
            message = (error as? RelayError)?.message ?? RelayError.unreachableRelay.message
        }
    }

    func pair(watchName: String, tvIds: [String]) async {
        guard let admin = settings.admin() else { return }
        do {
            let opened = try await admin.openPairing(watchName: watchName, tvIds: tvIds)
            code = (opened.code, opened.expiresAt)
        } catch {
            message = (error as? RelayError)?.message ?? RelayError.unreachableRelay.message
        }
    }

    func removeWatch(_ w: RelayWatch) async {
        guard let admin = settings.admin() else { return }
        do {
            try await admin.removeWatch(id: w.id)
            await refresh()
        } catch {
            message = (error as? RelayError)?.message ?? RelayError.unreachableRelay.message
        }
    }
}

struct RelayView: View {
    @State private var screen = RelayScreen()
    @State private var host = AdminSettings().host
    @State private var setupText = ""
    @State private var newTVName = ""
    @State private var newTVAddress = ""
    @State private var newTVAccent = "red"
    @State private var watchName = "My watch"
    @State private var watchTVs: Set<String> = []
    @State private var removing: RelayWatch?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Ember Relay").font(.title2.weight(.semibold))
                    Spacer()
                    if screen.settings.isReady {
                        Button("Refresh") { Task { await screen.refresh() } }
                    }
                }
                Text("The always-on box on your network that lets watches control your TVs.")
                    .font(.caption).foregroundStyle(Theme.ashDim)
                if let m = screen.message {
                    Label(m, systemImage: "exclamationmark.triangle.fill")
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.coal, in: RoundedRectangle(cornerRadius: 8))
                }
                if screen.settings.isReady {
                    tvsSection
                    watchesSection
                    Button("Disconnect from this relay", role: .destructive) { screen.disconnect() }
                        .buttonStyle(.borderless)
                        .foregroundStyle(Theme.ashDim)
                } else {
                    connectSection
                }
            }
            .padding(24)
            .frame(maxWidth: 640, alignment: .leading)
        }
        .foregroundStyle(Theme.ash)
        .background(Theme.soot)
        .task { await screen.refresh() }
        .confirmationDialog("Remove \(removing?.name ?? "this watch")?", isPresented: .init(
            get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let w = removing { Task { await screen.removeWatch(w) } }
                removing = nil
            }
        } message: {
            Text("It stops working right away. You can pair it again later.")
        }
    }

    private var connectSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect").font(.headline)
            TextField("Relay address (address:port)", text: $host)
                .textFieldStyle(.roundedBorder)
            Text("Paste the two lines from the relay's setup.txt:").font(.caption).foregroundStyle(Theme.ashDim)
            TextEditor(text: $setupText)
                .font(.system(.caption, design: .monospaced))
                .frame(height: 56)
                .scrollContentBackground(.hidden)
                .background(Theme.sootRaised, in: RoundedRectangle(cornerRadius: 6))
            Button("Connect") { Task { await screen.connect(host: host, setupText: setupText); setupText = "" } }
                .disabled(host.isEmpty || setupText.isEmpty)
        }
    }

    private var tvsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TVs").font(.headline)
            ForEach(screen.tvs) { tv in
                HStack {
                    Circle().fill(tv.reachable ? Color.green : Theme.ashDim).frame(width: 8, height: 8)
                        .accessibilityLabel(tv.reachable ? "Reachable" : "Not reachable")
                    Text(tv.name)
                    Text(tv.accent == "blue" ? "Blue" : "Red").font(.caption).foregroundStyle(Theme.ashDim)
                    Spacer()
                    Button("Remove", role: .destructive) { Task { await screen.removeTV(tv) } }
                        .buttonStyle(.borderless)
                }
            }
            if let waiting = screen.waitingForAllow, screen.tvs.first(where: { $0.id == waiting })?.reachable != true {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("Accept \u{201C}Allow USB debugging\u{201D} on the TV (tick Always allow).")
                }
                .font(.callout)
            }
            HStack {
                TextField("Name", text: $newTVName).frame(width: 140)
                TextField("TV address", text: $newTVAddress).frame(width: 150)
                Picker("", selection: $newTVAccent) {
                    Text("Red").tag("red")
                    Text("Blue").tag("blue")
                }
                .labelsHidden()
                .frame(width: 80)
                Button("Add TV") {
                    let (n, a, c) = (newTVName, newTVAddress, newTVAccent)
                    newTVName = ""
                    newTVAddress = ""
                    Task { await screen.addTV(name: n, address: a, accent: c) }
                }
                .disabled(newTVName.isEmpty || newTVAddress.isEmpty || screen.busy)
            }
            .textFieldStyle(.roundedBorder)
        }
    }

    private var watchesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Watches").font(.headline)
            ForEach(screen.watches) { w in
                HStack {
                    Image(systemName: "applewatch").foregroundStyle(Theme.ember)
                    Text(w.name)
                    Text(w.tvIds.compactMap { id in screen.tvs.first { $0.id == id }?.name }.joined(separator: ", "))
                        .font(.caption).foregroundStyle(Theme.ashDim)
                    Spacer()
                    Button("Remove", role: .destructive) { removing = w }.buttonStyle(.borderless)
                }
            }
            if let code = screen.code, code.expires > .now {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Enter this code on the watch").font(.callout)
                    Text(code.value)
                        .font(.system(size: 44, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.ember)
                        .textSelection(.enabled)
                    Text(code.expires, style: .timer).font(.caption).foregroundStyle(Theme.ashDim)
                }
                .padding(12)
                .background(Theme.sootRaised, in: RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Pair a watch").font(.subheadline)
                TextField("Watch name", text: $watchName).textFieldStyle(.roundedBorder).frame(width: 220)
                ForEach(screen.tvs) { tv in
                    Toggle(tv.name, isOn: .init(
                        get: { watchTVs.contains(tv.id) },
                        set: { on in if on { watchTVs.insert(tv.id) } else { watchTVs.remove(tv.id) } }))
                }
                Button("Show pairing code") {
                    Task { await screen.pair(watchName: watchName, tvIds: screen.tvs.map(\.id).filter(watchTVs.contains)) }
                }
                .disabled(watchName.isEmpty || watchTVs.isEmpty)
            }
        }
    }
}
