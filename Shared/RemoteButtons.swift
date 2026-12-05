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
/// Opens the TV's Settings screen.
struct TVSettingsButton: View {
    @Environment(AppModel.self) private var model
    var size: CGFloat = 40

    var body: some View {
        Button { Haptics.tap(); Task { await model.openTVSettings() } } label: {
            Image(systemName: "gearshape.2")
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .foregroundStyle(RemoteStyle.symbol)
                .background(RemoteStyle.button, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("TV settings")
        .help("Open the TV's Settings")
    }
}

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
                .foregroundStyle(RemoteStyle.symbol)
                .background(RemoteStyle.button, in: Circle())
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
                .fill(RemoteStyle.ring)
                .overlay(Circle().strokeBorder(Theme.ember, lineWidth: 3))
                .shadow(color: Theme.ember.opacity(0.55), radius: 14)
                .frame(width: ring, height: ring)
            arrow(.up, "chevron.up", "Up").offset(y: -ring * 0.36)
            arrow(.down, "chevron.down", "Down").offset(y: ring * 0.36)
            arrow(.left, "chevron.left", "Left").offset(x: -ring * 0.36)
            arrow(.right, "chevron.right", "Right").offset(x: ring * 0.36)
            Button { Haptics.tap(); model.press(.select) } label: {
                #if os(iOS)
                // Like the watch: black with a red OK, on the solid red ring.
                Circle()
                    .fill(Color.black)
                    .overlay(Text("OK").font(.system(size: center * 0.3, weight: .bold)).foregroundStyle(Theme.ember))
                    .frame(width: center, height: center)
                #else
                Circle()
                    .fill(RadialGradient(colors: [Theme.core, Theme.ember], center: .center,
                                         startRadius: 2, endRadius: center / 2))
                    .frame(width: center, height: center)
                #endif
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
                .foregroundStyle(RemoteStyle.arrow)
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

/// The remote's colours. On iPhone they match the watch: solid red with black
/// markings. The Mac keeps its dark buttons with red symbols.
enum RemoteStyle {
    #if os(iOS)
    static let button = Theme.ember
    static let symbol = Color.black
    static let ring = Theme.ember
    static let arrow = Color.black
    #else
    static let button = Theme.sootRaised
    static let symbol = Theme.ash
    static let ring = Theme.sootRaised
    static let arrow = Theme.ash
    #endif
}

/// A choice of a few options: on iPhone, the selected one is solid red with
/// black text and the rest are red-outlined, instead of iOS's grey segments.
struct EmberSegmented<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(value: Value, title: String)]

    var body: some View {
        #if os(iOS)
        HStack(spacing: 6) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = selection == option.value
                Button {
                    Haptics.tap()
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(on ? Color.black : Theme.ember)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(on ? Theme.ember : Color.black, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.ember, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        #else
        Picker("", selection: $selection) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, o in Text(o.title).tag(o.value) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        #endif
    }
}

/// A solid red action button with black text (iPhone); stays red and only
/// dims while unavailable, so it never flashes grey.
struct EmberActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(Color.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Theme.ember, in: RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
