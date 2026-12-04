import RelayKit
import SwiftUI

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
            ArrowsPage()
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

/// A round red button that sends one command.
struct CommandButton: View {
    @EnvironmentObject private var model: WatchModel
    let command: RelayCommand
    let symbol: String
    let label: String
    var size: CGFloat = 44
    var filled = false

    var body: some View {
        Button {
            Task { await model.press(command) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .frame(width: size, height: size)
                .foregroundStyle(filled ? .white : WatchTheme.ember)
                .background(filled ? WatchTheme.ember : WatchTheme.coal, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
