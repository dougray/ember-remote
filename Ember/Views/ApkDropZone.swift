import SwiftUI
import UniformTypeIdentifiers

/// Drop an .apk anywhere on the window to install it on the TV.
struct ApkDropZone: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var targeted = false
    @State private var installing: String?
    @State private var done: String?

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted || installing != nil {
                    ZStack {
                        Color.black.opacity(0.8)
                        VStack(spacing: 10) {
                            if let installing {
                                ProgressView()
                                Text("Installing \(installing)…")
                            } else {
                                Image(systemName: "square.and.arrow.down").font(.largeTitle)
                                Text("Drop to install on the TV")
                            }
                        }
                        .foregroundStyle(Theme.ash)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.ember, lineWidth: 3).padding(8))
                }
            }
            .overlay(alignment: .bottom) {
                if let done {
                    Text(done)
                        .padding(10)
                        .background(Theme.sootRaised, in: Capsule())
                        .foregroundStyle(Theme.ash)
                        .padding()
                        .task {
                            try? await Task.sleep(for: .seconds(4))
                            self.done = nil
                        }
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                guard let provider = providers.first, installing == nil else { return false }
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, url.pathExtension.lowercased() == "apk" else {
                        Task { @MainActor in model.statusMessage = "Only .apk files can be installed." }
                        return
                    }
                    Task { @MainActor in await install(url) }
                }
                return true
            }
    }

    @MainActor private func install(_ url: URL) async {
        installing = url.lastPathComponent
        if await model.install(url) { done = "Installed \(url.deletingPathExtension().lastPathComponent)" }
        installing = nil
    }
}

extension View {
    func apkDropZone() -> some View { modifier(ApkDropZone()) }
}
