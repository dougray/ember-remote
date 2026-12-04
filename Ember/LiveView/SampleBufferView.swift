import AVFoundation
import SwiftUI

/// Hosts an AVSampleBufferDisplayLayer, which decodes H.264 in hardware.
final class SampleBufferNSView: NSView {
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        displayLayer.videoGravity = .resizeAspect
        displayLayer.backgroundColor = NSColor.black.cgColor
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The display layer is the view's own layer, so AppKit keeps it sized.
    override func makeBackingLayer() -> CALayer { displayLayer }

    func enqueue(_ sample: CMSampleBuffer) {
        let renderer = displayLayer.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        renderer.enqueue(sample)
    }
}

struct SampleBufferView: NSViewRepresentable {
    let view: SampleBufferNSView
    func makeNSView(context: Context) -> SampleBufferNSView { view }
    func updateNSView(_ nsView: SampleBufferNSView, context: Context) {}
}
