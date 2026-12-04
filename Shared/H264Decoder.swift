import CoreMedia
import EmberCore

/// Turns NAL units into CMSampleBuffers that AVSampleBufferDisplayLayer and
/// AVAssetWriter take directly. No decoding happens here; the display layer
/// decodes in hardware.
final class H264Decoder {
    private var sps: Data?
    private var pps: Data?
    private(set) var format: CMVideoFormatDescription?
    private let clock = CMClockGetHostTimeClock()

    /// A sample for a picture slice, or nil for parameter sets and anything
    /// before the first SPS/PPS.
    func sample(for unit: NALUnit) -> CMSampleBuffer? {
        switch unit.type {
        case 7:
            if sps != unit.data { sps = unit.data; format = nil }
            return nil
        case 8:
            if pps != unit.data { pps = unit.data; format = nil }
            return nil
        case 1, 5:
            guard let format = format ?? makeFormat() else { return nil }
            return makeSample(unit.data, format: format, keyframe: unit.type == 5)
        default:
            return nil
        }
    }

    private func makeFormat() -> CMVideoFormatDescription? {
        guard let sps, let pps else { return nil }
        var desc: CMVideoFormatDescription?
        let status = sps.withUnsafeBytes { s in
            pps.withUnsafeBytes { p in
                let pointers = [s.bindMemory(to: UInt8.self).baseAddress!, p.bindMemory(to: UInt8.self).baseAddress!]
                let sizes = [sps.count, pps.count]
                return CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: 2, parameterSetPointers: pointers,
                    parameterSetSizes: sizes, nalUnitHeaderLength: 4, formatDescriptionOut: &desc)
            }
        }
        format = status == noErr ? desc : nil
        return format
    }

    private func makeSample(_ nal: Data, format: CMVideoFormatDescription, keyframe: Bool) -> CMSampleBuffer? {
        // AVCC: 4-byte big-endian length, then the unit.
        var avcc = Data(count: 4)
        let len = UInt32(nal.count).bigEndian
        withUnsafeBytes(of: len) { avcc.replaceSubrange(0..<4, with: $0) }
        avcc.append(nal)

        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: avcc.count, blockAllocator: nil,
            customBlockSource: nil, offsetToData: 0, dataLength: avcc.count, flags: 0,
            blockBufferOut: &block) == noErr, let block else { return nil }
        let copied = avcc.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: avcc.count)
        }
        guard copied == noErr else { return nil }

        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(clock), decodeTimeStamp: .invalid)
        var size = avcc.count
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 1, sampleTimingArray: &timing, sampleSizeEntryCount: 1,
            sampleSizeArray: &size, sampleBufferOut: &sample) == noErr, let sample else { return nil }

        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            if !keyframe {
                CFDictionarySetValue(dict, Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                                     Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
        }
        return sample
    }
}
