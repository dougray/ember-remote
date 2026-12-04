import RelayKit
import SwiftUI

/// Settings › Advanced › Use Ember Relay: the relay's address and the
/// 6-digit code shown on the Mac.
struct PairView: View {
    @EnvironmentObject private var model: WatchModel
    var onPaired: () -> Void = {}
    @State private var host = RelayDefaults.host
    @State private var code = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image("Logo").resizable().scaledToFit().frame(height: 34).accessibilityLabel("Ember")
                Text("Pair with Ember Relay").font(.footnote)
                TextField("Relay address", text: $host)
                    .textContentType(.URL)
                TextField("6-digit code", text: $code)
                    .textContentType(.oneTimeCode)
                if let message {
                    Text(message).font(.footnote).foregroundStyle(WatchTheme.ember).multilineTextAlignment(.center)
                }
                Button(busy ? "Pairing…" : "Pair") { Task { await pair() } }
                    .disabled(busy || host.isEmpty || code.filter(\.isNumber).count != 6)
            }
        }
        #if DEBUG
        // Simulator checks: `simctl launch … -EmberPairHost h:p -EmberPairCode 123456` pairs on launch.
        .task {
            guard let h = UserDefaults.standard.string(forKey: "EmberPairHost"),
                  let c = UserDefaults.standard.string(forKey: "EmberPairCode") else { return }
            host = h
            code = c
            await pair()
        }
        #endif
    }

    private func pair() async {
        busy = true
        defer { busy = false }
        message = nil
        let digits = code.filter(\.isNumber)
        let address = host.contains(":") ? host : "\(host):\(RelayDefaults.port)"
        do {
            let (credentials, _) = try await RelayClient.pair(host: address, code: digits)
            try WatchCredentials.save(credentials)
            model.paired(with: RelayClient(credentials: credentials))
            await model.refresh()
            onPaired()
        } catch {
            message = (error as? RelayError)?.message ?? "Couldn't save the pairing on this watch."
        }
    }
}
