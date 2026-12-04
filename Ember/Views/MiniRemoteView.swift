import SwiftUI
import EmberCore

/// The menu-bar remote: just enough to pause, navigate and go home.
struct MiniRemoteView: View {
    @Environment(AppModel.self) private var model
    @Environment(SecondScreenController.self) private var screen
    @Environment(\.openWindow) private var openWindow

    /// One line about the second screen, for the menu bar.
    private var screenStatus: String? {
        switch screen.state {
        case .idle: nil
        case .needsPermission: "Needs Screen Recording permission."
        case .installingReceiver: "Installing Ember Receiver…"
        case .openingReceiver: "Opening Ember Receiver…"
        case .connecting: "Connecting…"
        case .waitingForDisplayChoice: "macOS is asking what to show on the TV."
        case .streaming(let rtt): rtt.map { "On the TV · \($0) ms" } ?? "On the TV"
        case .blocked(let why), .ended(let why): why
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            if model.devices.count > 1 {
                Picker("TV", selection: Binding(
                    get: { model.current?.id },
                    set: { id in
                        if let d = model.devices.first(where: { $0.id == id }) { Task { await model.switchTo(d) } }
                    })) {
                    ForEach(model.devices) { Text($0.name).tag(Optional($0.id)) }
                }
                .labelsHidden()
            } else if let current = model.current {
                Text(current.name).font(.headline).foregroundStyle(Theme.ash)
            }
            StatusBanner()
            if model.current == nil {
                Text("No TV connected yet.").foregroundStyle(Theme.ash)
            } else {
                DPad(diameter: 140)
                HStack(spacing: 14) {
                    RemoteButton(key: .back, symbol: "arrow.uturn.backward", label: "Back", size: 34)
                    RemoteButton(key: .home, symbol: "house.fill", label: "Home", size: 34)
                    RemoteButton(key: .playPause, symbol: "playpause.fill", label: "Play/Pause", size: 34)
                }
            }
            if model.current != nil {
                Button(screen.isActive ? "Stop second screen" : "Start second screen") {
                    Task {
                        if screen.isActive { await screen.stop(); return }
                        await screen.start()
                        // Anything that needs the user's action is explained,
                        // with its buttons, in the main window.
                        switch screen.state {
                        case .needsPermission, .blocked:
                            openWindow(id: "main")
                            NSApp.activate()
                        default: break
                        }
                    }
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Theme.ember)
                if let line = screenStatus {
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(Theme.ashDim)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            HStack {
                Button("Open Ember") {
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.ash)
        }
        .padding(16)
        .frame(width: 240)
        .background(Theme.soot)
        .environment(\.colorScheme, .dark)
    }
}
