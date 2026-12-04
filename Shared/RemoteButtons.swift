import SwiftUI
import EmberCore
#if canImport(UIKit)
import UIKit
#endif

/// A light tap you can feel on iPhone; nothing on the Mac.
enum Haptics {
    @MainActor static func tap() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
}

/// A remote button: one tap, one press.
struct RemoteButton: View {
    @Environment(AppModel.self) private var model
    let key: RemoteKey
    let symbol: String
    let label: String
    var size: CGFloat = 40

    var body: some View {
        Button { Haptics.tap(); model.press(key) } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(Theme.ash)
                .background(Theme.sootRaised, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The d-pad: an ember ring with a select button in the middle. This is
/// the one loud element in the app.
struct DPad: View {
    @Environment(AppModel.self) private var model
    var diameter: CGFloat = 200

    var body: some View {
        let ring = diameter
        let center = diameter * 0.42
        ZStack {
            Circle()
                .fill(Theme.sootRaised)
                .overlay(Circle().strokeBorder(Theme.ember, lineWidth: 3))
                .shadow(color: Theme.ember.opacity(0.55), radius: 14)
                .frame(width: ring, height: ring)
            arrow(.up, "chevron.up", "Up").offset(y: -ring * 0.36)
            arrow(.down, "chevron.down", "Down").offset(y: ring * 0.36)
            arrow(.left, "chevron.left", "Left").offset(x: -ring * 0.36)
            arrow(.right, "chevron.right", "Right").offset(x: ring * 0.36)
            Button { Haptics.tap(); model.press(.select) } label: {
                Circle()
                    .fill(RadialGradient(colors: [Theme.core, Theme.ember], center: .center,
                                         startRadius: 2, endRadius: center / 2))
                    .frame(width: center, height: center)
            }
            .buttonStyle(PressStyle())
            .help("Select (Return)")
            .accessibilityLabel("Select")
        }
        .frame(width: ring, height: ring)
    }

    private func arrow(_ key: RemoteKey, _ symbol: String, _ label: String) -> some View {
        Button { Haptics.tap(); model.press(key) } label: {
            Image(systemName: symbol)
                .font(.system(size: diameter * 0.11, weight: .bold))
                .foregroundStyle(Theme.ash)
                .frame(width: diameter * 0.26, height: diameter * 0.26)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(label)
        .accessibilityLabel(label)
    }
}

/// Dims and shrinks slightly while held, so a click is visible.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
