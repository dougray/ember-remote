import SwiftUI
import UniformTypeIdentifiers
import EmberCore

/// TVs, adding a TV, installing an APK, the app in front, about.
struct MoreTab: View {
    @Environment(AppModel.self) private var model
    @State private var importing = false
    @State private var installing = false

    var body: some View {
        List {
            StatusBanner().listRowBackground(Color.clear)
            Section("TVs") {
                ForEach(model.devices) { d in
                    Button { Task { await model.switchTo(d) } } label: {
                        HStack {
                            Image(systemName: model.current?.id == d.id ? "tv.fill" : "tv")
                                .foregroundStyle(model.current?.id == d.id ? Theme.ember : Theme.ashDim)
                            Text(d.name)
                            Spacer()
                            if model.current?.id == d.id && model.isConnected { Text("Connected").font(.caption).foregroundStyle(Theme.ashDim) }
                        }
                    }
                    .swipeActions { Button("Forget", role: .destructive) { model.forget(d) } }
                }
                NavigationLink("Add a TV") { ScrollView { SetupView().padding() }.emberScreen() }
            }
            .listRowBackground(Theme.sootRaised)
            Section("Apple Watch") {
                NavigationLink("Ember Relay (optional)") { WatchRelayView() }
            }
            .listRowBackground(Theme.sootRaised)
            Section("Install an app") {
                Button { importing = true } label: {
                    HStack {
                        Label("Install an APK from Files…", systemImage: "square.and.arrow.down")
                        if installing { Spacer(); ProgressView() }
                    }
                }
                .disabled(installing || !model.isConnected)
            }
            .listRowBackground(Theme.sootRaised)
            Section("The app on the TV") {
                Button("Force-stop it", systemImage: "xmark.octagon") { Task { await model.forceStop() } }
                Button("Relaunch it", systemImage: "arrow.clockwise") { Task { await model.relaunch() } }
            }
            .disabled(!model.isConnected)
            .listRowBackground(Theme.sootRaised)
            Section {
                Text("Ember is free and open source (MIT).").foregroundStyle(Theme.ashDim)
            }
            .listRowBackground(Theme.sootRaised)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "apk") ?? .data]) { result in
            guard case .success(let url) = result else { return }
            install(url)
        }
    }

    /// Files hands over a security-scoped URL; copy it before installing.
    private func install(_ picked: URL) {
        installing = true
        Task {
            defer { installing = false }
            let copy = FileManager.default.temporaryDirectory.appending(path: picked.lastPathComponent)
            let ok = picked.startAccessingSecurityScopedResource()
            defer { if ok { picked.stopAccessingSecurityScopedResource() } }
            try? FileManager.default.removeItem(at: copy)
            do {
                try FileManager.default.copyItem(at: picked, to: copy)
            } catch {
                model.statusMessage = "Couldn't read that file."
                return
            }
            defer { try? FileManager.default.removeItem(at: copy) }
            if await model.install(copy) { model.statusMessage = "Installed \(picked.deletingPathExtension().lastPathComponent)." }
        }
    }
}
