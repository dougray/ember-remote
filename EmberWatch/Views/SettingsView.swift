import RelayKit
import SwiftUI

/// Advanced: use an Ember Relay instead of the iPhone, for a watch that
/// should work with the phone away. Most people never need this.
struct SettingsView: View {
    @EnvironmentObject private var model: WatchModel
    @State private var pairing = false
    @State private var usingRelay = WatchCredentials.load() != nil

    var body: some View {
        List {
            Section {
                Text(usingRelay ? "Using Ember Relay." : "Using your iPhone.")
                    .font(.footnote)
            }
            Section("Advanced") {
                if usingRelay {
                    Button("Stop using Ember Relay", role: .destructive) {
                        try? WatchCredentials.save(nil)
                        usingRelay = false
                        model.paired(with: calls(for: .phone, phone: EmberWatchApp.phone))
                        Task { await model.refresh() }
                    }
                } else {
                    Text("To use an Ember Relay, set it up on your iPhone: Ember Remote › More › Apple Watch.")
                        .font(.footnote)
                    Button("Enter code on watch") { pairing = true }
                }
            }
        }
        .navigationTitle("Settings")
        .onAppear { usingRelay = WatchCredentials.load() != nil }
        .sheet(isPresented: $pairing, onDismiss: { usingRelay = WatchCredentials.load() != nil }) {
            PairView(onPaired: { pairing = false })
        }
    }
}
