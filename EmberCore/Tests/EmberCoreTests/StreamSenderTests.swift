import Foundation
import Network
import Testing
@testable import EmberCore

/// A pretend receiver on 127.0.0.1: sends hello, answers pings (unless
/// told to go silent), records what it gets, and can stop reading.
final class FakeReceiver: @unchecked Sendable {
    let listener: NWListener
    private let q = DispatchQueue(label: "fake-receiver")
    private let lock = NSLock()
    private var decoder = WireDecoder()
    private var conn: NWConnection?
    private var _received: [WireMessage] = []
    var silent = false
    private var reading = true

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] c in self?.accept(c) }
        listener.start(queue: q)
    }

    var port: Int { Int(listener.port?.rawValue ?? 0) }
    var received: [WireMessage] { lock.withLock { _received } }

    func waitReady() async { while listener.port == nil || listener.port?.rawValue == 0 { try? await Task.sleep(for: .milliseconds(10)) } }

    private func accept(_ c: NWConnection) {
        conn = c
        c.start(queue: q)
        let hello = WireVector.all().first { $0.name == "hello" }!.bytes
        c.send(content: hello, completion: .idempotent)
        receive()
    }

    func stopReading() { q.sync { reading = false } }
    func resumeReading() { q.async { self.reading = true; self.receive() } }

    private func receive() {
        guard reading, let c = conn else { return }
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, _ in
            guard let self else { return }
            if let data, let msgs = try? self.decoder.feed(data) {
                self.lock.withLock { self._received += msgs }
                for m in msgs where !self.silent {
                    if m.type == .ping {
                        c.send(content: Wire.encode(WireMessage(type: .pong, ptsMicros: m.ptsMicros)), completion: .idempotent)
                    } else if m.type == .videoFrame {
                        c.send(content: Wire.encode(WireMessage(type: .frameAck, ptsMicros: m.ptsMicros)), completion: .idempotent)
                    }
                }
            }
            if !done { self.receive() }
        }
    }

    func stop() { listener.cancel(); conn?.cancel() }
}

final class EventBox: @unchecked Sendable {
    private let lock = NSLock()
    private var events: [LinkEvent] = []
    func add(_ e: LinkEvent) { lock.withLock { events.append(e) } }
    var all: [LinkEvent] { lock.withLock { events } }
    func wait(_ seconds: Double, _ match: (LinkEvent) -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if all.contains(where: match) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return all.contains(where: match)
    }
}

func frame(key: Bool, size: Int, pts: UInt64, sets: Data? = nil) -> EncodedFrame {
    EncodedFrame(annexB: Data([0, 0, 0, 1, key ? 0x65 : 0x41]) + Data(count: size), isKeyframe: key, ptsMicros: pts, parameterSets: sets)
}

@Suite(.serialized) struct StreamSenderTests {
    @Test func connectsAndGetsHello() async throws {
        let rx = try FakeReceiver(); await rx.waitReady(); defer { rx.stop() }
        let events = EventBox()
        let tx = StreamSender(host: "127.0.0.1", port: rx.port) { events.add($0) }
        tx.start(); defer { tx.stop() }
        let hello = Hello(version: 1, name: "tv.example", maxWidth: 1920, maxHeight: 1080, hevc: false)
        #expect(await events.wait(2) { $0 == .connected(hello) })
    }

    @Test func rttReported() async throws {
        let rx = try FakeReceiver(); await rx.waitReady(); defer { rx.stop() }
        let events = EventBox()
        let tx = StreamSender(host: "127.0.0.1", port: rx.port) { events.add($0) }
        tx.start(); defer { tx.stop() }
        #expect(await events.wait(1.5) { if case .rtt = $0 { true } else { false } })
    }

    @Test func lostWhenServerGoesSilent() async throws {
        let rx = try FakeReceiver(); await rx.waitReady(); defer { rx.stop() }
        rx.silent = true
        let events = EventBox()
        let tx = StreamSender(host: "127.0.0.1", port: rx.port, lostAfter: 0.5) { events.add($0) }
        tx.start(); defer { tx.stop() }
        #expect(await events.wait(1.5) { if case .lost = $0 { true } else { false } })
    }

    @Test func lostWhenNobodyListens() async throws {
        let events = EventBox()
        let tx = StreamSender(host: "127.0.0.1", port: 1, lostAfter: 0.5) { events.add($0) }
        tx.start(); defer { tx.stop() }
        #expect(await events.wait(2) { if case .lost = $0 { true } else { false } })
    }

    @Test func configSentWithParameterSets() async throws {
        let rx = try FakeReceiver(); await rx.waitReady(); defer { rx.stop() }
        let events = EventBox()
        let tx = StreamSender(host: "127.0.0.1", port: rx.port) { events.add($0) }
        tx.start(); defer { tx.stop() }
        _ = await events.wait(2) { if case .connected = $0 { true } else { false } }
        let sets = Data([0, 0, 0, 1, 0x67, 1, 0, 0, 0, 1, 0x68, 2])
        tx.send(frame(key: true, size: 10, pts: 5, sets: sets), width: 1920, height: 1080)
        try await Task.sleep(for: .milliseconds(300))
        let media = rx.received.filter { $0.type == .videoConfig || $0.type == .videoFrame }
        #expect(media.map(\.type) == [.videoConfig, .videoFrame])
        var expected = sets; expected.append(be16: 1920); expected.append(be16: 1080)
        #expect(media.first?.payload == expected)
        #expect(media.last?.payload.first == 1)  // keyframe flag
    }

    @Test func dropsDeltaFramesWhenBacklogged() async throws {
        let rx = try FakeReceiver(); await rx.waitReady(); defer { rx.stop() }
        let events = EventBox()
        let tx = StreamSender(host: "127.0.0.1", port: rx.port, maxUnackedBytes: 300_000) { events.add($0) }
        tx.start(); defer { tx.stop() }
        _ = await events.wait(2) { if case .connected = $0 { true } else { false } }
        rx.stopReading()
        for i in 0..<200 {
            tx.send(frame(key: i % 50 == 0, size: 100_000, pts: UInt64(i)), width: 1920, height: 1080)
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(tx.droppedFrames > 0)
        // Bounded by what's unacknowledged, not by local queues: at most the
        // budget plus the keyframes that are always let through.
        #expect(tx.peakUnackedBytes <= 300_000 + 100_100 * 4)
        rx.resumeReading()
        try await Task.sleep(for: .seconds(1.5))
        let frames = rx.received.filter { $0.type == .videoFrame }
        #expect(frames.filter { $0.payload.first == 1 }.count == 4)
        #expect(await events.wait(2) { $0 == .keyframeRequested })
    }

    /// After any drop, nothing but a keyframe may follow, or the TV would
    /// decode frames whose references are missing.
    @Test func noDeltaFramesBetweenADropAndTheNextKeyframe() async throws {
        let rx = try FakeReceiver(); await rx.waitReady(); defer { rx.stop() }
        let events = EventBox()
        let tx = StreamSender(host: "127.0.0.1", port: rx.port, maxUnackedBytes: 300_000) { events.add($0) }
        tx.start(); defer { tx.stop() }
        _ = await events.wait(2) { if case .connected = $0 { true } else { false } }
        rx.stopReading()
        for i in 0..<120 {
            if i == 60 { rx.resumeReading() }
            tx.send(frame(key: i % 40 == 0, size: 100_000, pts: UInt64(i)), width: 1920, height: 1080)
            try await Task.sleep(for: .milliseconds(i < 60 ? 1 : 15))
        }
        try await Task.sleep(for: .seconds(1))
        let pts = rx.received.filter { $0.type == .videoFrame }.map { (Int($0.ptsMicros), $0.payload.first == 1) }
        #expect(tx.droppedFrames > 0)
        for (prev, next) in zip(pts, pts.dropFirst()) where next.0 != prev.0 + 1 {
            #expect(next.1, "frame \(next.0) follows a gap after \(prev.0) but isn't a keyframe")
        }
    }
}
