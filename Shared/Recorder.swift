import AVFoundation

/// Writes the live view's H.264 samples straight into an .mp4, with no
/// re-encoding.
@MainActor
final class Recorder {
    private let writer: AVAssetWriter
    private var input: AVAssetWriterInput?
    private var started = false
    let url: URL

    init(url: URL) throws {
        self.url = url
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    }

    func append(_ sample: CMSampleBuffer) {
        if input == nil {
            // Wait for a keyframe so the file starts on a full picture.
            guard Self.isKeyframe(sample), let format = CMSampleBufferGetFormatDescription(sample) else { return }
            let i = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format)
            i.expectsMediaDataInRealTime = true
            guard writer.canAdd(i) else { return }
            writer.add(i)
            input = i
            writer.startWriting()
            writer.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(sample))
            started = true
        }
        if let input, input.isReadyForMoreMediaData { input.append(sample) }
    }

    /// Finishes the file. Returns nil if nothing was recorded.
    func finish() async -> URL? {
        guard started, let input else {
            writer.cancelWriting()
            return nil
        }
        input.markAsFinished()
        await writer.finishWriting()
        return writer.status == .completed ? url : nil
    }

    nonisolated static func isKeyframe(_ sample: CMSampleBuffer) -> Bool {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]],
              let first = attachments.first else { return true }
        return first[kCMSampleAttachmentKey_NotSync] as? Bool != true
    }
}
