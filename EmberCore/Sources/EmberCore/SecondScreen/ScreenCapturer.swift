#if os(macOS)
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

public enum CaptureSource: Equatable, Sendable {
    case display(CGDirectDisplayID)
    case window(CGWindowID)
}

public enum CaptureError: Error, Equatable, Sendable {
    case noPermission
    case sourceNotFound
}

/// Frames of a display or one window, as BGRA pixel buffers, through
/// ScreenCaptureKit. Needs the Screen Recording permission.
public final class ScreenCapturer: NSObject, SCStreamOutput, @unchecked Sendable {
    public static func hasPermission() -> Bool { CGPreflightScreenCaptureAccess() }
    public static func requestPermission() { CGRequestScreenCaptureAccess() }

    private var stream: SCStream?
    private let onFrame: @Sendable (CVPixelBuffer, UInt64) -> Void
    private let q = DispatchQueue(label: "org.embertv.capture", qos: .userInteractive)

    public init(source: CaptureSource, width: Int, height: Int, fps: Int,
                onFrame: @escaping @Sendable (CVPixelBuffer, UInt64) -> Void) async throws {
        self.onFrame = onFrame
        super.init()
        guard Self.hasPermission() else { throw CaptureError.noPermission }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        let filter: SCContentFilter
        switch source {
        case .display(let id):
            guard let d = content.displays.first(where: { $0.displayID == id }) else { throw CaptureError.sourceNotFound }
            filter = SCContentFilter(display: d, excludingWindows: [])
        case .window(let id):
            guard let w = content.windows.first(where: { $0.windowID == id }) else { throw CaptureError.sourceNotFound }
            filter = SCContentFilter(desktopIndependentWindow: w)
        }
        let config = SCStreamConfiguration()
        config.width = width
        config.height = height
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(fps))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.queueDepth = 3
        config.showsCursor = true
        config.capturesAudio = false
        let s = SCStream(filter: filter, configuration: config, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: q)
        try await s.startCapture()
        stream = s
    }

    public func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pb = CMSampleBufferGetImageBuffer(sample) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sample)
        onFrame(pb, UInt64(max(0, pts.seconds) * 1_000_000))
    }
}
#endif
