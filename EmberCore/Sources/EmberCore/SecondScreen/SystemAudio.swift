#if os(macOS)
import AVFAudio
import AudioToolbox
import CoreAudio
import Foundation

public enum AudioError: Error, Equatable, Sendable {
    case converterFailed
    case tapFailed(OSStatus)
}

/// Float32 PCM (48 kHz stereo) → AAC-LC at 128 kbps, one Data per packet of
/// 1024 frames. The receiver's MediaCodec decodes it with the
/// AudioSpecificConfig below.
public final class AACEncoder: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let inFormat: AVAudioFormat
    private let outFormat: AVAudioFormat
    private let lock = NSLock()
    private var pending: AVAudioPCMBuffer?

    public init(sampleRate: Double = 48_000, channels: Int = 2) throws {
        guard let inF = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels)) else {
            throw AudioError.converterFailed
        }
        var desc = AudioStreamBasicDescription(mSampleRate: sampleRate, mFormatID: kAudioFormatMPEG4AAC,
                                               mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: 1024,
                                               mBytesPerFrame: 0, mChannelsPerFrame: UInt32(channels),
                                               mBitsPerChannel: 0, mReserved: 0)
        guard let outF = AVAudioFormat(streamDescription: &desc),
              let conv = AVAudioConverter(from: inF, to: outF) else { throw AudioError.converterFailed }
        conv.bitRate = 128_000
        converter = conv
        inFormat = inF
        outFormat = outF
    }

    /// AAC-LC (object type 2), 48 kHz (index 3), stereo.
    public var audioSpecificConfig: Data {
        let objectType: UInt8 = 2, rateIndex: UInt8 = 3, channels = UInt8(outFormat.channelCount)
        return Data([objectType << 3 | rateIndex >> 1, (rateIndex & 1) << 7 | channels << 3])
    }

    public func encode(_ pcm: AVAudioPCMBuffer, ptsMicros: UInt64) -> [Data] {
        lock.withLock {
            pending = pcm
            var packets: [Data] = []
            while true {
                let out = AVAudioCompressedBuffer(format: outFormat, packetCapacity: 8,
                                                  maximumPacketSize: max(converter.maximumOutputPacketSize, 1536))
                var error: NSError?
                let status = converter.convert(to: out, error: &error) { [weak self] _, inputStatus in
                    guard let self, let p = self.pending else { inputStatus.pointee = .noDataNow; return nil }
                    self.pending = nil
                    inputStatus.pointee = .haveData
                    return p
                }
                for i in 0..<Int(out.packetCount) {
                    let d = out.packetDescriptions![i]
                    packets.append(Data(bytes: out.data + Int(d.mStartOffset), count: Int(d.mDataByteSize)))
                }
                if status != .haveData || out.packetCount == 0 { break }
            }
            return packets
        }
    }

    /// An MPEG-4 ES descriptor wrapping the AudioSpecificConfig: the magic
    /// cookie Core Audio's AAC decoder expects.
    static func esdsCookie(_ asc: Data) -> Data {
        func desc(_ tag: UInt8, _ body: Data) -> Data { Data([tag, UInt8(body.count)]) + body }
        let decSpecific = desc(0x05, asc)
        let decConfig = desc(0x04, Data([0x40, 0x15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]) + decSpecific)
        let sl = desc(0x06, Data([0x02]))
        return desc(0x03, Data([0, 0, 0]) + decConfig + sl)
    }
}

/// Everything the Mac plays, via a Core Audio process tap. With `muteMac`
/// the Mac's own output goes silent while the tap exists; destroying it (or
/// the app exiting) gives the sound back. Needs the Audio Recording
/// permission, asked for by macOS the first time.
@available(macOS 14.2, *)
public final class SystemAudioTap: @unchecked Sendable {
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let onPCM: @Sendable (AVAudioPCMBuffer, UInt64) -> Void
    private var format: AVAudioFormat?
    /// Encoding and sending happen here, never on Core Audio's real-time thread.
    private let work = DispatchQueue(label: "org.embertv.audio", qos: .userInteractive)

    public init(muteMac: Bool, onPCM: @escaping @Sendable (AVAudioPCMBuffer, UInt64) -> Void) throws {
        self.onPCM = onPCM
        let me = Self.processObject(pid: getpid())
        let tap = CATapDescription(stereoGlobalTapButExcludeProcesses: me.map { [$0] } ?? [])
        tap.uuid = UUID()
        tap.muteBehavior = muteMac ? .muted : .unmuted
        tap.isPrivate = true
        var status = AudioHardwareCreateProcessTap(tap, &tapID)
        guard status == noErr else { throw AudioError.tapFailed(status) }

        // The output device drives the clock; the tap rides along.
        var aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Ember TV Audio",
            kAudioAggregateDeviceUIDKey: "org.embertv.tap.\(tap.uuid.uuidString)",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tap.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
        ]
        if let output = Self.defaultOutputUID() {
            aggregate[kAudioAggregateDeviceMainSubDeviceKey] = output
            aggregate[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: output]]
        }
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { stop(); throw AudioError.tapFailed(status) }

        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        status = AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &asbd)
        guard status == noErr, let f = AVAudioFormat(streamDescription: &asbd) else { stop(); throw AudioError.tapFailed(status) }
        format = f

        let bytesPerFrame = max(1, Int(f.streamDescription.pointee.mBytesPerFrame))
        let deliver = onPCM
        let work = self.work
        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, nil) { _, input, inputTime, _, _ in
            let first = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).first
            let frames = Int(first?.mDataByteSize ?? 0) / bytesPerFrame
            guard frames > 0, let copy = SystemAudioTap.copyPCM(input, format: f, frames: frames) else { return }
            let pts = AudioConvertHostTimeToNanos(inputTime.pointee.mHostTime) / 1000
            // The copy is new and handed over whole; nothing else touches it.
            nonisolated(unsafe) let owned = copy
            work.async { deliver(owned, pts) }
        }
        guard status == noErr, let procID else { stop(); throw AudioError.tapFailed(status) }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { stop(); throw AudioError.tapFailed(status) }
    }

    /// Tears down in reverse order. Mac sound comes back when the tap goes.
    public func stop() {
        if let procID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    deinit { stop() }

    /// Copies a Core Audio buffer list into a buffer Ember owns, buffer by
    /// buffer, so it works for interleaved and per-channel layouts alike.
    static func copyPCM(_ list: UnsafePointer<AudioBufferList>, format: AVAudioFormat, frames: Int) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        copy.frameLength = AVAudioFrameCount(frames)
        let src = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        let dst = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        for (s, var d) in zip(src, dst) {
            let n = min(Int(s.mDataByteSize), Int(d.mDataByteSize))
            if let from = s.mData, let to = d.mData { memcpy(to, from, n) }
            d.mDataByteSize = UInt32(n)
        }
        return copy
    }

    static func defaultOutputUID() -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return nil }
        addr.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }

    static func processObject(pid: pid_t) -> AudioObjectID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var p = pid
        var obj = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                                UInt32(MemoryLayout<pid_t>.size), &p, &size, &obj)
        return status == noErr && obj != kAudioObjectUnknown ? obj : nil
    }
}

/// Tap → resample to 48 kHz stereo if needed → AAC packets.
@available(macOS 14.2, *)
public final class TVAudio: AudioHandle, @unchecked Sendable {
    private var tap: SystemAudioTap?
    private let encoder: AACEncoder
    private var resampler: AVAudioConverter?
    private let target = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!

    public init(muteMac: Bool, onConfig: @escaping @Sendable (Int, Int, Data) -> Void,
                onPacket: @escaping @Sendable (Data, UInt64) -> Void) throws {
        let enc = try AACEncoder()
        encoder = enc
        onConfig(48_000, 2, enc.audioSpecificConfig)
        tap = try SystemAudioTap(muteMac: muteMac) { [weak self] pcm, pts in
            guard let self, let ready = self.to48kStereo(pcm) else { return }
            for p in enc.encode(ready, ptsMicros: pts) { onPacket(p, pts) }
        }
    }

    public func stop() {
        tap?.stop()
        tap = nil
    }

    private func to48kStereo(_ pcm: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if pcm.format.sampleRate == 48_000, pcm.format.channelCount == 2, pcm.format.commonFormat == .pcmFormatFloat32,
           !pcm.format.isInterleaved { return pcm }
        if resampler == nil || resampler?.inputFormat != pcm.format { resampler = AVAudioConverter(from: pcm.format, to: target) }
        guard let r = resampler else { return nil }
        let frames = AVAudioFrameCount(Double(pcm.frameLength) * 48_000 / pcm.format.sampleRate) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: frames) else { return nil }
        var fed = false
        var error: NSError?
        r.convert(to: out, error: &error) { _, status in
            if fed { status.pointee = .noDataNow; return nil }
            fed = true
            status.pointee = .haveData
            return pcm
        }
        return error == nil ? out : nil
    }
}
#endif
