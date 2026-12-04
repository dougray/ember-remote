import AVFoundation
import Photos
import SwiftUI
import EmberCore

/// Hosts an AVSampleBufferDisplayLayer, which decodes H.264 in hardware.
final class SampleBufferUIView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }  // layerClass above

    override init(frame: CGRect) {
        super.init(frame: frame)
        displayLayer.videoGravity = .resizeAspect
        backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func enqueue(_ sample: CMSampleBuffer) {
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sample)
    }
}

struct SampleBufferRepresentable: UIViewRepresentable {
    let view: SampleBufferUIView
    func makeUIView(context: Context) -> SampleBufferUIView { view }
    func updateUIView(_ uiView: SampleBufferUIView, context: Context) {}
}

/// The TV's screen on the phone. Screenshots and recordings go to Photos.
struct LiveTab: View {
    @Environment(AppModel.self) private var model
    @State private var video = SampleBufferUIView()
    @State private var streamTask: Task<Void, Never>?
    @State private var recorder: Recorder?
    @State private var error: String?
    @State private var saved: String?
    @State private var receiving = false
    @State private var still: UIImage?
    @State private var showStill = true
    @State private var visible = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 14) {
            StatusBanner()
            ZStack {
                SampleBufferRepresentable(view: video)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        // The TV sends video only when the picture changes, and
                        // each run opens on a black frame; a screenshot stands in.
                        if showStill, let still { Image(uiImage: still).resizable().aspectRatio(16 / 9, contentMode: .fit) }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.ember.opacity(0.5)))
                if let error {
                    Text(error).padding()
                } else if !receiving && still == nil {
                    ProgressView("Connecting to the TV's screen…")
                }
            }
            HStack(spacing: 20) {
                Button("Screenshot", systemImage: "camera", action: screenshot)
                Button(recorder == nil ? "Record" : "Stop", systemImage: recorder == nil ? "record.circle" : "stop.circle.fill",
                       action: toggleRecording)
                    .foregroundStyle(recorder == nil ? Theme.ash : Theme.core)
                    .disabled(!receiving)
            }
            .buttonStyle(.bordered)
            if let saved { Text(saved).font(.caption).foregroundStyle(Theme.ashDim) }
            Text("Netflix, Prime Video and other protected apps show black here. That's the app's copy protection, not Ember.")
                .font(.caption)
                .foregroundStyle(Theme.ashDim)
            Spacer()
        }
        .padding()
        .onAppear { visible = true; start() }
        .onDisappear { visible = false; stop() }
        // The socket dies while the phone sleeps: stop quietly, start fresh on return.
        .onChange(of: phase) { _, now in
            if now == .background { stop() } else if now == .active, visible { start() }
        }
    }

    private func start() {
        guard streamTask == nil, let current = model.current else { return }
        error = nil
        receiving = false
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
                guard phase == .active, !Task.isCancelled else { return }   // suspended, not a real failure
                self.error = AppModel.message(for: error)
                if case ADBError.unreachable = error { model.report(error) }
            }
            streamTask = nil
        }
    }

    private func refreshStill() {
        guard let current = model.current else { return }
        Task {
            if let png = try? await model.client.screencap(current.address), let image = UIImage(data: png) { still = image }
        }
    }

    private func stop() {
        streamTask?.cancel()
        streamTask = nil
        if recorder != nil { toggleRecording() }
    }

    private func screenshot() {
        guard let current = model.current else { return }
        Task {
            do {
                let png = try await model.client.screencap(current.address)
                try await Photos.save { $0.addResource(with: .photo, data: png, options: nil) }
                saved = "Screenshot saved to Photos."
            } catch {
                model.statusMessage = AppModel.message(for: error)
            }
        }
    }

    private func toggleRecording() {
        if let r = recorder {
            recorder = nil
            Task {
                guard let url = await r.finish() else { return }
                defer { try? FileManager.default.removeItem(at: url) }
                do {
                    try await Photos.save { $0.addResource(with: .video, fileURL: url, options: nil) }
                    saved = "Recording saved to Photos."
                } catch {
                    model.statusMessage = AppModel.message(for: error)
                }
            }
        } else {
            let url = FileManager.default.temporaryDirectory.appending(path: "Ember-\(UUID().uuidString).mp4")
            recorder = try? Recorder(url: url)
        }
    }
}

/// Adding to Photos only: Ember never reads the library.
enum Photos {
    struct Denied: LocalizedError {
        var errorDescription: String? { "Ember can't add to Photos. Allow it in Settings → Ember → Photos." }
    }

    static func save(_ fill: @escaping @Sendable (PHAssetCreationRequest) -> Void) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Denied() }
        try await PHPhotoLibrary.shared().performChanges { fill(PHAssetCreationRequest.forAsset()) }
    }
}
