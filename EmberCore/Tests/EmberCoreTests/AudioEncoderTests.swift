import AVFAudio
import Foundation
import Testing
@testable import EmberCore

func sine(_ hz: Double, seconds: Double, rate: Double = 48_000) -> AVAudioPCMBuffer {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
    let frames = AVAudioFrameCount(seconds * rate)
    let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
    b.frameLength = frames
    for ch in 0..<2 {
        let p = b.floatChannelData![ch]
        for i in 0..<Int(frames) { p[i] = Float(0.5 * sin(2 * .pi * hz * Double(i) / rate)) }
    }
    return b
}

@Suite struct AudioEncoderTests {
    @Test func ascIsAACLC48kStereo() throws {
        let enc = try AACEncoder()
        #expect([UInt8](enc.audioSpecificConfig) == [0x11, 0x90])
    }

    @Test func encodesSineToAAC() throws {
        let enc = try AACEncoder()
        var packets: [Data] = []
        // Feed in 10 ms chunks like the tap does.
        let all = sine(440, seconds: 1)
        for start in stride(from: 0, to: Int(all.frameLength), by: 480) {
            packets += enc.encode(slice(all, from: start, count: 480), ptsMicros: UInt64(start) * 1_000_000 / 48_000)
        }
        #expect(packets.count >= 45)
        #expect(packets.allSatisfy { !$0.isEmpty && $0.count < 2048 })
    }

    @Test func roundTripKeepsThePitch() throws {
        let enc = try AACEncoder()
        let all = sine(440, seconds: 1)
        var packets: [Data] = []
        for start in stride(from: 0, to: Int(all.frameLength), by: 480) {
            packets += enc.encode(slice(all, from: start, count: 480), ptsMicros: 0)
        }
        let pcm = try decodeAAC(packets, asc: enc.audioSpecificConfig)
        let samples = Array(UnsafeBufferPointer(start: pcm.floatChannelData![0], count: Int(pcm.frameLength))).dropFirst(4800)
        var crossings = 0
        for (a, b) in zip(samples, samples.dropFirst()) where a < 0 && b >= 0 { crossings += 1 }
        let hz = Double(crossings) / (Double(samples.count) / 48_000)
        print("decoded pitch \(String(format: "%.1f", hz)) Hz")
        #expect(abs(hz - 440) < 5)
    }
}

func slice(_ b: AVAudioPCMBuffer, from start: Int, count: Int) -> AVAudioPCMBuffer {
    let n = min(count, Int(b.frameLength) - start)
    let out = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: AVAudioFrameCount(n))!
    out.frameLength = AVAudioFrameCount(n)
    for ch in 0..<Int(b.format.channelCount) {
        out.floatChannelData![ch].update(from: b.floatChannelData![ch] + start, count: n)
    }
    return out
}

func decodeAAC(_ packets: [Data], asc: Data) throws -> AVAudioPCMBuffer {
    var desc = AudioStreamBasicDescription(mSampleRate: 48_000, mFormatID: kAudioFormatMPEG4AAC, mFormatFlags: 0,
                                           mBytesPerPacket: 0, mFramesPerPacket: 1024, mBytesPerFrame: 0,
                                           mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0)
    let inFormat = AVAudioFormat(streamDescription: &desc)!
    let outFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    let conv = AVAudioConverter(from: inFormat, to: outFormat)!
    conv.magicCookie = AACEncoder.esdsCookie(asc)
    let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: AVAudioFrameCount(packets.count * 1024 + 4096))!
    var i = 0
    var error: NSError?
    while i < packets.count {
        let chunk = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: 4096)!
        _ = conv.convert(to: chunk, error: &error) { _, status in
            guard i < packets.count else { status.pointee = .noDataNow; return nil }
            let p = packets[i]; i += 1
            let cb = AVAudioCompressedBuffer(format: inFormat, packetCapacity: 1, maximumPacketSize: p.count)
            p.withUnsafeBytes { cb.data.copyMemory(from: $0.baseAddress!, byteCount: p.count) }
            cb.packetDescriptions!.pointee = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(p.count))
            cb.packetCount = 1
            cb.byteLength = UInt32(p.count)
            status.pointee = .haveData
            return cb
        }
        if let error { throw error }
        let n = Int(chunk.frameLength)
        for ch in 0..<2 { (out.floatChannelData![ch] + Int(out.frameLength)).update(from: chunk.floatChannelData![ch], count: n) }
        out.frameLength += AVAudioFrameCount(n)
    }
    return out
}

@Suite struct TapCopyTests {
    @Test func copiesInterleavedStereo() throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: true)!
        let src = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4)!
        src.frameLength = 4
        let p = src.audioBufferList.pointee.mBuffers.mData!.assumingMemoryBound(to: Float.self)
        for i in 0..<8 { p[i] = Float(i) }  // L0 R0 L1 R1 …
        let copy = try #require(SystemAudioTap.copyPCM(src.audioBufferList, format: format, frames: 4))
        let q = copy.audioBufferList.pointee.mBuffers.mData!.assumingMemoryBound(to: Float.self)
        #expect((0..<8).map { q[$0] } == (0..<8).map(Float.init))
    }

    @Test func copiesNonInterleavedStereo() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        let src = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4)!
        src.frameLength = 4
        for ch in 0..<2 { for i in 0..<4 { src.floatChannelData![ch][i] = Float(ch * 10 + i) } }
        let copy = try #require(SystemAudioTap.copyPCM(src.audioBufferList, format: format, frames: 4))
        #expect((0..<4).map { copy.floatChannelData![1][$0] } == [10, 11, 12, 13])
        #expect(copy.frameLength == 4)
    }
}
