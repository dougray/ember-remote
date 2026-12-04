import SwiftUI
import EmberCore

/// The remote, sized for a thumb.
struct RemoteTab: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                StatusBanner()
                DPad(diameter: 270)
                row([(.back, "arrow.uturn.backward", "Back"), (.home, "house", "Home"), (.menu, "line.3.horizontal", "Menu")])
                row([(.rewind, "backward.fill", "Rewind"), (.playPause, "playpause.fill", "Play or pause"), (.fastForward, "forward.fill", "Fast-forward")])
                row([(.volumeDown, "speaker.minus", "Volume down"), (.mute, "speaker.slash", "Mute"), (.volumeUp, "speaker.plus", "Volume up")])
                row([(.sleep, "moon.zzz", "Sleep"), (.wake, "sun.max", "Wake")])
                TypeTextView()
            }
            .padding()
        }
    }

    private func row(_ keys: [(RemoteKey, String, String)]) -> some View {
        HStack(spacing: 30) {
            ForEach(keys, id: \.0) { k in RemoteButton(key: k.0, symbol: k.1, label: k.2, size: 60) }
        }
    }
}
