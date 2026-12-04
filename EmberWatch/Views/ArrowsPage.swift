import RelayKit
import SwiftUI

/// Page 2: arrows with OK in the middle, then Back and Home.
struct ArrowsPage: View {
    var body: some View {
        VStack(spacing: 4) {
            CommandButton(command: .up, symbol: "chevron.up", label: "Up", size: 38)
            HStack(spacing: 4) {
                CommandButton(command: .left, symbol: "chevron.left", label: "Left", size: 38)
                CommandButton(command: .ok, symbol: "circle.fill", label: "OK", size: 50, filled: true)
                CommandButton(command: .right, symbol: "chevron.right", label: "Right", size: 38)
            }
            CommandButton(command: .down, symbol: "chevron.down", label: "Down", size: 38)
            HStack {
                CommandButton(command: .back, symbol: "arrow.uturn.backward", label: "Back", size: 32)
                Spacer()
                CommandButton(command: .home, symbol: "house.fill", label: "Home", size: 32)
            }
            .padding(.horizontal, 10)
        }
    }
}
