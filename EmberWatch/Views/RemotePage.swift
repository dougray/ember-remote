import RelayKit
import SwiftUI
import WatchKit

/// The whole remote on one page, laid out like the iPhone's: power, the TV's
/// name and Home across the top; the glowing d-pad ring with OK in the middle;
/// Back, volume and play/pause along the bottom. The Crown is volume too.
struct RemotePage: View {
    @EnvironmentObject private var model: WatchModel

    var body: some View {
        GeometryReader { geo in
            let ring = min(geo.size.width * 0.78, geo.size.height * 0.56)
            VStack(spacing: 4) {
                HStack {
                    CommandButton(command: .power, symbol: "power", label: "Power", size: 28, solid: true)
                    Spacer(minLength: 2)
                    TVTitle()
                    Spacer(minLength: 2)
                    CommandButton(command: .home, symbol: "house", label: "Home", size: 28, solid: true)
                }
                ZStack {
                    Circle()
                        .fill(WatchTheme.ember)
                        .shadow(color: WatchTheme.ember.opacity(0.55), radius: 8)
                        .frame(width: ring, height: ring)
                    arrow(.up, "chevron.up", "Up").offset(y: -ring * 0.36)
                    arrow(.down, "chevron.down", "Down").offset(y: ring * 0.36)
                    arrow(.left, "chevron.left", "Left").offset(x: -ring * 0.36)
                    arrow(.right, "chevron.right", "Right").offset(x: ring * 0.36)
                    okButton(size: ring * 0.4)
                }
                .frame(width: ring, height: ring)
                HStack {
                    CommandButton(command: .back, symbol: "arrow.uturn.backward", label: "Back", size: 32, solid: true)
                    Spacer(minLength: 2)
                    CommandButton(command: .volumeDown, symbol: "speaker.minus", label: "Volume down", size: 32, solid: true)
                    Spacer(minLength: 2)
                    CommandButton(command: .playPause, symbol: "playpause.fill", label: "Play or pause", size: 32, solid: true)
                    Spacer(minLength: 2)
                    CommandButton(command: .volumeUp, symbol: "speaker.plus", label: "Volume up", size: 32, solid: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 2)
    }

    /// Black with a red edge, so it stands out on the red ring.
    private func okButton(size: CGFloat) -> some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            Task { await model.press(.ok) }
        } label: {
            Circle()
                .fill(Color.black)
                .overlay(Text("OK").font(.system(size: size * 0.32, weight: .bold)).foregroundStyle(WatchTheme.ember))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(WatchPressStyle())
        .accessibilityLabel("OK")
    }

    private func arrow(_ c: RelayCommand, _ symbol: String, _ label: String) -> some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            Task { await model.press(c) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(Color.black)
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(WatchPressStyle())
        .accessibilityLabel(label)
    }
}
