import RelayKit
import SwiftUI

/// Page 1: play/pause, volume, and power tucked in the corner.
struct RemotePage: View {
    @EnvironmentObject private var model: WatchModel
    @State private var picking = false

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                CommandButton(command: .power, symbol: "power", label: "Power", size: 28)
                Spacer()
                title
                Spacer()
                Color.clear.frame(width: 28, height: 28)
            }
            CommandButton(command: .playPause, symbol: "playpause.fill", label: "Play or pause", size: 78, filled: true)
            HStack {
                CommandButton(command: .volumeDown, symbol: "minus", label: "Volume down")
                Spacer()
                Text("volume").font(.caption2).foregroundStyle(WatchTheme.dim)
                Spacer()
                CommandButton(command: .volumeUp, symbol: "plus", label: "Volume up")
            }
        }
        .padding(.horizontal, 6)
        .sheet(isPresented: $picking) { TVPicker() }
    }

    @ViewBuilder private var title: some View {
        let name = (model.currentTV?.name ?? "Ember").uppercased()
        if model.showsPicker {
            Button { picking = true } label: {
                Text("\(name) ▾").font(.caption2.weight(.semibold)).lineLimit(1)
            }
            .buttonStyle(.plain)
            .foregroundStyle(WatchTheme.ember)
            .accessibilityLabel("Choose TV, now \(model.currentTV?.name ?? "none")")
        } else {
            Text(name).font(.caption2.weight(.semibold)).lineLimit(1).foregroundStyle(WatchTheme.ember)
        }
    }
}
