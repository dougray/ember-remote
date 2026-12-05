import RelayKit
import SwiftUI
import WatchKit

/// Remote, Arrows, Apps: swipe sideways between them. The Digital Crown is volume everywhere.
struct MainPages: View {
    @EnvironmentObject private var model: WatchModel
    @State private var crown = 0.0
    @State private var lastCrown = 0.0

    var body: some View {
        NavigationStack { pages }
    }

    private var pages: some View {
        TabView {
            RemotePage()
            AppsPage()
        }
        .tabViewStyle(.page)
        .focusable()
        .digitalCrownRotation($crown, from: -10_000, through: 10_000, by: 1,
                              sensitivity: .low, isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, value in
            model.crown(delta: value - lastCrown)
            lastCrown = value
        }
        .overlay(alignment: .bottom) {
            if let line = model.errorLine {
                Text(line)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .padding(6)
                    .background(WatchTheme.coal, in: RoundedRectangle(cornerRadius: 8))
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isStaticText)
            }
        }
        .task { await model.refresh() }
    }
}

/// A round button that sends one command: dark with a red symbol like the
/// iPhone remote, or glowing red (`filled`) for the main action.
struct CommandButton: View {
    @EnvironmentObject private var model: WatchModel
    let command: RelayCommand
    let symbol: String
    let label: String
    var size: CGFloat = 44
    var filled = false
    /// Solid red with a black symbol (the remote page's main buttons).
    var solid = false

    var body: some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            Task { await model.press(command) }
        } label: {
            ZStack {
                if solid {
                    Circle().fill(WatchTheme.ember)
                } else if filled {
                    Circle()
                        .fill(RadialGradient(colors: [WatchTheme.core, WatchTheme.ember], center: .center,
                                             startRadius: 0, endRadius: size / 2))
                        .shadow(color: WatchTheme.ember.opacity(0.6), radius: 8)
                } else {
                    Circle().fill(WatchTheme.sootRaised)
                }
                Image(systemName: symbol)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(solid ? Color.black : filled ? Color.white : WatchTheme.ash)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
        }
        .buttonStyle(WatchPressStyle())
        .accessibilityLabel(label)
    }
}

struct WatchPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// The Ember logo across the top; once a second TV is paired, the current
/// TV's name with ▾ to switch.
struct TVTitle: View {
    @EnvironmentObject private var model: WatchModel
    @State private var picking = false

    var body: some View {
        Group {
            if model.showsPicker {
                Button { picking = true } label: {
                    Text("\((model.currentTV?.name ?? "").uppercased()) ▾")
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(WatchTheme.ember)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Choose TV, now \(model.currentTV?.name ?? "none")")
            } else {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 26)
                    .accessibilityLabel("Ember Remote")
            }
        }
        .sheet(isPresented: $picking) { TVPicker() }
    }
}
