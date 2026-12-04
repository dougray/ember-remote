import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var mediaKeys = true
    @State private var folder = URL(fileURLWithPath: NSHomeDirectory())

    var body: some View {
        Form {
            Toggle("Media keys control the TV", isOn: $mediaKeys)
                .onChange(of: mediaKeys) { _, on in
                    model.settings.mediaKeysEnabled = on
                    model.updateMediaKeys()
                }
            Text("Play/pause, next and previous go to the TV. Volume keys stay with the Mac.")
                .font(.caption).foregroundStyle(Theme.ashDim)
            LabeledContent("Screenshots and recordings") {
                HStack {
                    Text(folder.path(percentEncoded: false)).lineLimit(1).truncationMode(.middle)
                    Button("Choose…", action: choose)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.soot)
        .foregroundStyle(Theme.ash)
        .frame(width: 460)
        .onAppear {
            mediaKeys = model.settings.mediaKeysEnabled
            folder = model.settings.captureFolder
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        folder = url
        model.settings.captureFolder = url
    }
}
