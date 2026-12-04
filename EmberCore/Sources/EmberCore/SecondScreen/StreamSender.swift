import Foundation
import Network

public enum LinkEvent: Equatable, Sendable {
    case connected(Hello)
    case rtt(milliseconds: Int)
    case keyframeRequested
    case lost(String)
}

/// Sends the stream to a receiver over TCP and watches the link.
///
/// Latency is protected over completeness. The receiver acknowledges every
/// video frame, so the sender knows how much video is really in flight,
/// including what sits in the OS's socket buffers. Past `maxUnackedBytes`
/// (about 150 ms of video), delta frames and audio are dropped; config and
/// keyframes never are. After a dropped delta, nothing but a keyframe goes
/// out, so the TV never decodes frames with missing references, and a
/// keyframe is requested once the backlog clears. The link counts as lost
/// when nothing has come back for `lostAfter` seconds; pings go every 0.5 s.
public final class StreamSender: @unchecked Sendable {
    static let pingEvery = 0.5

    private let host: String
    private let port: Int
    private let lostAfter: Double
    private let maxUnackedBytes: Int
    private let onEvent: @Sendable (LinkEvent) -> Void
    private let q = DispatchQueue(label: "org.embertv.sender")
    private let lock = NSLock()

    private var connection: NWConnection?
    private var decoder = WireDecoder()
    private var timer: DispatchSourceTimer?
    private var lastHeard = DispatchTime.now()
    private var unacked: [(pts: UInt64, bytes: Int)] = []
    private var unackedBytes = 0
    private var awaitingKeyframe = false
    private var keyframeAsked = false
    private var finished = false
    private var _dropped = 0
    private var _peak = 0

    public var droppedFrames: Int { lock.withLock { _dropped } }
    var peakUnackedBytes: Int { lock.withLock { _peak } }

    /// About 150 ms of video at `bitRate`.
    public static func budget(bitRate: Int) -> Int { bitRate / 8 * 15 / 100 }

    public init(host: String, port: Int = 47800, lostAfter: Double = 3,
                maxUnackedBytes: Int = StreamSender.budget(bitRate: 12_000_000),
                onEvent: @escaping @Sendable (LinkEvent) -> Void) {
        self.host = host
        self.port = port
        self.lostAfter = lostAfter
        self.maxUnackedBytes = maxUnackedBytes
        self.onEvent = onEvent
    }

    public func start() {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let c = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(port))!,
                             using: NWParameters(tls: nil, tcp: tcp))
        connection = c
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.receive()
            case .failed(let e): self?.lose("connection failed: \(e)")
            default: break
            }
        }
        lastHeard = .now()
        c.start(queue: q)
        let t = DispatchSource.makeTimerSource(queue: q)
        t.schedule(deadline: .now() + Self.pingEvery, repeating: Self.pingEvery)
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    public func stop() {
        guard let c = connection else { return }
        c.send(content: Wire.encode(WireMessage(type: .bye)), completion: .contentProcessed { _ in c.cancel() })
        shutdown()
    }

    public func send(_ f: EncodedFrame, width: Int, height: Int) {
        if let sets = f.parameterSets {
            var payload = sets
            payload.append(be16: UInt16(width))
            payload.append(be16: UInt16(height))
            write(WireMessage(type: .videoConfig, ptsMicros: f.ptsMicros, payload: payload), droppable: false)
        }
        var payload = Data([f.isKeyframe ? 1 : 0])
        payload.append(f.annexB)
        write(WireMessage(type: .videoFrame, ptsMicros: f.ptsMicros, payload: payload), droppable: !f.isKeyframe,
              video: true)
    }

    public func sendAudioConfig(sampleRate: Int, channels: Int, asc: Data) {
        var payload = Data()
        payload.append(be32: UInt32(sampleRate))
        payload.append(UInt8(channels))
        payload.append(asc)
        write(WireMessage(type: .audioConfig, payload: payload), droppable: false)
    }

    public func sendAudio(_ aac: Data, ptsMicros: UInt64) {
        let over = lock.withLock { unackedBytes > maxUnackedBytes }
        guard !over else { lock.withLock { _dropped += 1 }; return }
        write(WireMessage(type: .audioFrame, ptsMicros: ptsMicros, payload: aac), droppable: false)
    }

    // MARK: Internals

    private func write(_ m: WireMessage, droppable: Bool, video: Bool = false) {
        guard let c = connection else { return }
        let bytes = Wire.encode(m)
        var askNow = false
        let accepted: Bool = lock.withLock {
            if finished { return false }
            if droppable && (awaitingKeyframe || unackedBytes > maxUnackedBytes) {
                _dropped += 1
                awaitingKeyframe = true
                askNow = shouldAskForKeyframe()
                return false
            }
            if video {
                if !droppable { awaitingKeyframe = false; keyframeAsked = false }
                unacked.append((m.ptsMicros, bytes.count))
                unackedBytes += bytes.count
                _peak = max(_peak, unackedBytes)
            }
            return true
        }
        if askNow { onEvent(.keyframeRequested) }
        guard accepted else { return }
        c.send(content: bytes, completion: .idempotent)
    }

    /// Call with the lock held. Once the backlog has mostly cleared, ask the
    /// encoder for a keyframe, once per drop episode.
    private func shouldAskForKeyframe() -> Bool {
        guard awaitingKeyframe, !keyframeAsked, unackedBytes < maxUnackedBytes / 2 else { return false }
        keyframeAsked = true
        return true
    }

    private func acknowledged(_ pts: UInt64) {
        let ask: Bool = lock.withLock {
            while let first = unacked.first {
                unacked.removeFirst()
                unackedBytes -= first.bytes
                if first.pts == pts { break }
            }
            return shouldAskForKeyframe()
        }
        if ask { onEvent(.keyframeRequested) }
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.lastHeard = .now()
                do {
                    for m in try self.decoder.feed(data) { self.handle(m) }
                } catch {
                    self.lose("bad data from receiver")
                    return
                }
            }
            if done || error != nil { self.lose("receiver closed the connection") } else { self.receive() }
        }
    }

    private func handle(_ m: WireMessage) {
        switch m.type {
        case .hello:
            if let h = try? Hello.decode(m.payload) { onEvent(.connected(h)) }
        case .pong:
            let ms = Int((Self.nowMicros() &- m.ptsMicros) / 1000)
            onEvent(.rtt(milliseconds: ms))
        case .keyframeRequest:
            onEvent(.keyframeRequested)
        case .frameAck:
            acknowledged(m.ptsMicros)
        case .bye:
            lose("the TV closed the receiver")
        default:
            break
        }
    }

    private func tick() {
        if DispatchTime.now().uptimeNanoseconds - lastHeard.uptimeNanoseconds > UInt64(lostAfter * 1e9) {
            lose("timeout")
            return
        }
        guard let c = connection else { return }
        c.send(content: Wire.encode(WireMessage(type: .ping, ptsMicros: Self.nowMicros())), completion: .idempotent)
    }

    private func lose(_ why: String) {
        let first: Bool = lock.withLock { defer { finished = true }; return !finished }
        guard first else { return }
        connection?.cancel()
        shutdown()
        onEvent(.lost(why))
    }

    private func shutdown() {
        lock.withLock { finished = true }
        timer?.cancel()
        timer = nil
    }

    static func nowMicros() -> UInt64 { DispatchTime.now().uptimeNanoseconds / 1000 }
}
