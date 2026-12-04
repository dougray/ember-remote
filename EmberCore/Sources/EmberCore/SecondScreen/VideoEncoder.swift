import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

public struct EncodedFrame: Sendable {
    /// Annex-B NAL units (start codes, no lengths).
    public let annexB: Data
    public let isKeyframe: Bool
    public let ptsMicros: UInt64
    /// Annex-B SPS + PPS when they change (always on the first frame).
    public let parameterSets: Data?
}

public enum VideoEncoderError: Error, Equatable, Sendable {
    case sessionFailed(OSStatus)
}

/// Hardware H.264 tuned for latency: realtime, low-latency rate control,
/// no B-frames, a keyframe at least every 2 s or on request.
public final class VideoEncoder: @unchecked Sendable {
    private var session: VTCompressionSession?
    private let onFrame: @Sendable (EncodedFrame) -> Void
    private let lock = NSLock()
    private var forceKeyframe = false
    private var lastParameterSets: Data?

    public init(width: Int, height: Int, fps: Int = 60, bitRate: Int = 12_000_000,
                onFrame: @escaping @Sendable (EncodedFrame) -> Void) throws {
        self.onFrame = onFrame
        let spec = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl: true] as CFDictionary
        var s: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: nil, width: Int32(width), height: Int32(height), codecType: kCMVideoCodecType_H264,
            encoderSpecification: spec, imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &s)
        guard status == noErr, let s else { throw VideoEncoderError.sessionFailed(status) }
        let props: [CFString: Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_ProfileLevel: kVTProfileLevel_H264_High_AutoLevel,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            // Hand each frame back as soon as it's encoded, never held for lookahead.
            kVTCompressionPropertyKey_MaxFrameDelayCount: 0,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 2,
            kVTCompressionPropertyKey_ExpectedFrameRate: fps,
            kVTCompressionPropertyKey_AverageBitRate: bitRate,
        ]
        for (k, v) in props { VTSessionSetProperty(s, key: k, value: v as CFTypeRef) }
        VTCompressionSessionPrepareToEncodeFrames(s)
        session = s
    }

    public func encode(_ pixelBuffer: CVPixelBuffer, ptsMicros: UInt64) {
        guard let session else { return }
        let key: Bool = lock.withLock { defer { forceKeyframe = false }; return forceKeyframe }
        let props = key ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        let pts = CMTime(value: CMTimeValue(ptsMicros), timescale: 1_000_000)
        VTCompressionSessionEncodeFrame(session, imageBuffer: pixelBuffer, presentationTimeStamp: pts,
                                        duration: .invalid, frameProperties: props, infoFlagsOut: nil) {
            [weak self] status, _, sample in
            guard status == noErr, let sample, let self else { return }
            self.emit(sample, ptsMicros: ptsMicros)
        }
    }

    public func requestKeyframe() {
        lock.withLock { forceKeyframe = true }
    }

    public func invalidate() {
        guard let s = session else { return }
        VTCompressionSessionCompleteFrames(s, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(s)
        session = nil
    }

    deinit { invalidate() }

    private func emit(_ sample: CMSampleBuffer, ptsMicros: UInt64) {
        guard let block = CMSampleBufferGetDataBuffer(sample) else { return }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        let isKey = attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true

        var sets: Data?
        if isKey, let format = CMSampleBufferGetFormatDescription(sample) {
            let current = Self.parameterSets(format)
            let changed: Bool = lock.withLock {
                defer { lastParameterSets = current }
                return current != lastParameterSets
            }
            if changed { sets = current }
        }

        // AVCC (4-byte big-endian lengths) → Annex-B.
        var length = 0
        var pointer: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length,
                                          dataPointerOut: &pointer) == noErr, let pointer else { return }
        let avcc = Data(bytes: pointer, count: length)
        var annexB = Data(capacity: length + 16)
        var i = 0
        while i + 4 <= avcc.count {
            let n = Int(avcc.be32(at: i))
            guard i + 4 + n <= avcc.count else { break }
            annexB.append(contentsOf: [0, 0, 0, 1])
            annexB.append(avcc[(avcc.startIndex + i + 4)..<(avcc.startIndex + i + 4 + n)])
            i += 4 + n
        }
        onFrame(EncodedFrame(annexB: annexB, isKeyframe: isKey, ptsMicros: ptsMicros, parameterSets: sets))
    }

    static func parameterSets(_ format: CMFormatDescription) -> Data {
        var count = 0
        CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: 0, parameterSetPointerOut: nil,
                                                           parameterSetSizeOut: nil, parameterSetCountOut: &count,
                                                           nalUnitHeaderLengthOut: nil)
        var out = Data()
        for idx in 0..<count {
            var p: UnsafePointer<UInt8>?
            var size = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format, parameterSetIndex: idx, parameterSetPointerOut: &p,
                                                               parameterSetSizeOut: &size, parameterSetCountOut: nil,
                                                               nalUnitHeaderLengthOut: nil)
            if let p {
                out.append(contentsOf: [0, 0, 0, 1])
                out.append(p, count: size)
            }
        }
        return out
    }
}
