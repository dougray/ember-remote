import EmberCore
import SwiftUI

/// Use the TV as a second display: choose how, then Start.
struct SecondScreenView: View {
    @Environment(SecondScreenController.self) private var screen

    var body: some View {
        @Bindable var screen = screen
        VStack(alignment: .leading, spacing: 18) {
            Text("Second screen").font(.title2.weight(.semibold))
            Text("Use the TV as another display for this Mac, over your home Wi-Fi.")
                .foregroundStyle(Theme.ashDim)

            Form {
                Picker("Show", selection: $screen.options.mode) {
                    Text("Extend (a new display)").tag(ScreenMode.extend)
                    Text("Mirror this screen").tag(ScreenMode.mirror)
                    Text("One window").tag(ScreenMode.window)
                }
                if screen.options.mode == .window {
                    Picker("Window", selection: $screen.options.windowID) {
                        Text("Choose a window").tag(CGWindowID?.none)
                        ForEach(screen.windows, id: \.id) { w in Text(w.title).tag(CGWindowID?.some(w.id)) }
                    }
                    .task { await screen.refreshWindows() }
                }
                Picker("Resolution", selection: Binding(
                    get: { screen.options.width >= 3840 ? 4 : 1 },
                    set: { (screen.options.width, screen.options.height) = $0 == 4 ? (3840, 2160) : (1920, 1080) })) {
                    Text("1080p").tag(1)
                    if screen.receiverSupports4K { Text("4K").tag(4) }
                }
                Picker("Sound", selection: $screen.options.audio) {
                    Text("TV speakers").tag(AudioRoute.tvSpeakers)
                    Text("Mac speakers").tag(AudioRoute.macSpeakers)
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .frame(maxWidth: 520, maxHeight: screen.options.mode == .window ? 230 : 190)
            .disabled(screen.isActive)
            .onChange(of: screen.options) { screen.saveOptions() }

            HStack(spacing: 14) {
                if screen.isActive {
                    Button("Stop") { Task { await screen.stop() } }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button("Start") { Task { await screen.start() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(screen.options.mode == .window && screen.options.windowID == nil)
                }
                status
            }
            if let notice = screen.notice {
                Text(notice).foregroundStyle(Theme.core)
            }
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Theme.ash)
        .background(Theme.soot)
    }

    @ViewBuilder private var status: some View {
        switch screen.state {
        case .idle: EmptyView()
        case .needsPermission:
            Text("Ember needs Screen Recording permission.")
            Button("Open System Settings") { screen.requestPermission() }
        case .installingReceiver: progress("Installing Ember Receiver on the TV…")
        case .openingReceiver: progress("Opening Ember Receiver on the TV…")
        case .connecting: progress("Connecting…")
        case .waitingForDisplayChoice: progress(SessionCopy.choosePrompt)
        case .streaming(let rtt):
            Label(rtt.map { "On the TV · \($0) ms round trip" } ?? "On the TV", systemImage: "dot.radiowaves.left.and.right")
                .foregroundStyle(Theme.ember)
        case .blocked(let why), .ended(let why):
            Text(why).foregroundStyle(Theme.core)
        }
    }

    private func progress(_ text: String) -> some View {
        HStack { ProgressView().controlSize(.small); Text(text) }
    }
}
