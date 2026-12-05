import RelayKit
import SwiftUI
import WatchConnectivity

/// Pairs the Apple Watch with an Ember Relay from the phone, where typing is
/// easy, then hands the result to the watch. Optional: the watch works
/// through this iPhone without it.
struct WatchRelayView: View {
    @State private var host = ""
    @State private var code = ""
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Text("Ember Relay is an optional service you run on your own computer, so your watch can control the TV with this iPhone away. Most people don't need it.")
                    .font(.callout).foregroundStyle(Theme.ashDim)
            }
            .listRowBackground(Theme.sootRaised)
            Section("Pair the watch") {
                TextField("Relay address, e.g. relay.local", text: $host)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("6-digit code from the relay", text: $code)
                    .keyboardType(.numberPad)
                Button(busy ? "Pairing…" : "Pair and send to watch") { Task { await pair() } }
                    .disabled(busy || host.isEmpty || code.filter(\.isNumber).count != 6)
                if let message { Text(message).font(.callout).foregroundStyle(Theme.ember) }
            }
            .listRowBackground(Theme.sootRaised)
            Section {
                Button("Stop using Ember Relay on the watch", role: .destructive) {
                    send(WatchSetup.stopUsingRelay())
                    message = "The watch goes back to working through this iPhone."
                }
            }
            .listRowBackground(Theme.sootRaised)
        }
        .scrollContentBackground(.hidden)
        .tint(Theme.ember)
        .emberScreen()
    }

    private func pair() async {
        busy = true
        defer { busy = false }
        message = nil
        do {
            let (credentials, _) = try await RelayClient.pair(host: WatchSetup.normalizedHost(host),
                                                              code: code.filter(\.isNumber))
            send(WatchSetup.useRelay(credentials))
            code = ""
            message = "Paired. Sent to your watch; open Ember Remote there."
        } catch {
            message = (error as? RelayError)?.message ?? "Couldn't pair."
        }
    }

    /// Queued and delivered to the watch even if its app isn't open.
    private func send(_ setup: [String: Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            message = "This iPhone isn't connected to an Apple Watch."
            return
        }
        WCSession.default.transferUserInfo(setup)
    }
}
