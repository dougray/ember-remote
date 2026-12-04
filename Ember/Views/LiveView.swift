import AppKit
import SwiftUI
import EmberCore

/// The TV's screen in a Mac window, with screenshot and recording.
struct LiveView: View {
    @Environment(AppModel.self) private var model
    @State private var video = SampleBufferNSView()
    @State private var streamTask: Task<Void, Never>?
    @State private var recorder: Recorder?
    @State private var error: String?
    @State private var saved: String?
    @State private var receiving = false
    @State private var still: NSImage?
    @State private var showStill = true

    var body: some View {
        VStack(spacing: 12) {
            StatusBanner()
            ZStack {
                SampleBufferView(view: video)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        // The TV only sends video when the picture changes, and
                        // each stream opens on a black frame. Until real video
                        // arrives, a screenshot stands in.
                        if showStill, let still {
                            Image(nsImage: still).resizable().aspectRatio(16 / 9, contentMode: .fit)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.ember.opacity(0.5)))
                if let error {
                    Text(error).foregroundStyle(Theme.ash).padding()
                } else if !receiving && still == nil {
                    ProgressView("Connecting to the TV's screen…").foregroundStyle(Theme.ash)
                }
            }
            HStack {
                Button("Screenshot", systemImage: "camera", action: screenshot)
                Button(recorder == nil ? "Record" : "Stop recording",
                       systemImage: recorder == nil ? "record.circle" : "stop.circle.fill", action: toggleRecording)
                    .foregroundStyle(recorder == nil ? Theme.ash : Theme.core)
                    .disabled(!receiving)
                Spacer()
                if let saved {
                    Button("Show \(saved)") { revealLast() }.buttonStyle(.borderless)
                }
            }
            Text("Netflix, Prime Video and other protected apps show black here. That's the app's copy protection, not Ember.")
                .font(.caption)
                .foregroundStyle(Theme.ashDim)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
        .foregroundStyle(Theme.ash)
        .background(Theme.soot)
        .onAppear(perform: start)
        .onDisappear(perform: stop)
    }

    @State private var lastFile: URL?

    private func start() {
        guard streamTask == nil, let current = model.current else { return }
        error = nil
        let runner = model.runner
        let serial = current.address.serial
        let stream = ScreenStream(runner: runner, address: current.address, probe: {
            (try? await runner.run(["-s", serial, "get-state"], timeout: 5))?.text
                .trimmingCharacters(in: .whitespacesAndNewlines) == "device"
        })
        streamTask = Task {
            let decoder = H264Decoder()
            var gate = StillFrameGate()
            do {
                for try await unit in stream.nalUnits() {
                    switch gate.saw(nalType: unit.type) {
                    case .newRun: refreshStill()
                    case .showVideo: showStill = false
                    case .keepStill: showStill = true
                    case .ignore: break
                    }
                    guard let sample = decoder.sample(for: unit) else { continue }
                    receiving = true
                    video.enqueue(sample)
                    recorder?.append(sample)
                }
            } catch {
                self.error = AppModel.message(for: error)
                if case ADBError.unreachable = error { model.report(error) }
            }
        }
    }

    private func refreshStill() {
        guard let current = model.current else { return }
        Task {
            if let png = try? await model.client.screencap(current.address), let image = NSImage(data: png) {
                still = image
            }
        }
    }

    private func stop() {
        streamTask?.cancel()
        streamTask = nil
        if recorder != nil { toggleRecording() }
    }

    private func captureURL(_ ext: String) -> URL {
        let folder = model.settings.captureFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return folder.appending(path: "Ember-\(f.string(from: Date())).\(ext)")
    }

    private func screenshot() {
        guard let current = model.current else { return }
        Task {
            do {
                let png = try await model.client.screencap(current.address)
                let url = captureURL("png")
                try png.write(to: url)
                remember(url)
            } catch {
                model.statusMessage = AppModel.message(for: error)
            }
        }
    }

    private func toggleRecording() {
        if let r = recorder {
            recorder = nil
            Task { if let url = await r.finish() { remember(url) } }
        } else {
            do {
                recorder = try Recorder(url: captureURL("mp4"))
            } catch {
                model.statusMessage = "Couldn't start recording: \(error.localizedDescription)"
            }
        }
    }

    private func remember(_ url: URL) {
        lastFile = url
        saved = url.lastPathComponent
    }

    private func revealLast() {
        if let lastFile { NSWorkspace.shared.activateFileViewerSelecting([lastFile]) }
    }
}
