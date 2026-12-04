import Foundation
import Network

/// One TCP connection to a TV's adbd: the RSA handshake, then any number of
/// streams (shell, exec, writable) multiplexed over it.
actor ADBConnection {
    static let version: UInt32 = 0x0100_0001
    static let maxData: UInt32 = 256 * 1024

    let host: String
    let port: Int
    let keys: ADBKeys
    let timeout: Double
    private(set) var state: PairingState = .connecting

    private var conn: NWConnection?
    private var buffer = Data()
    private var signed = false
    private var opening: CheckedContinuation<PairingState, Error>?
    private var allowWaiters: [CheckedContinuation<PairingState, Never>] = []
    private let queue = DispatchQueue(label: "ember.adb")
    private var slots: [UInt32: Slot] = [:]
    private var nextLocal: UInt32 = 1
    /// The largest payload the TV accepts, from its CNXN (older adbd: 4 KB).
    private var peerMaxData: UInt32 = 4096
    /// An OPEN or WRTE the TV hasn't acknowledged within this long means the
    /// connection is gone (Wi-Fi dropped, or the socket died while the phone slept).
    private var ackTimeout: Double = 3
    /// Since when each stream has been waiting for an OKAY.
    private var awaitingAck: [UInt32: Date] = [:]

    /// One stream's bookkeeping, keyed by our (local) id.
    private final class Slot {
        var remote: UInt32 = 0
        var opened: CheckedContinuation<Void, Error>?
        var data: AsyncThrowingStream<Data, Error>.Continuation?
        var pipe: NativeInputPipe?
        var inFlight = false
    }

    init(host: String, port: Int, keys: ADBKeys, timeout: Double, ackTimeout: Double = 3) {
        self.host = host
        self.port = port
        self.keys = keys
        self.timeout = timeout
        self.ackTimeout = ackTimeout
    }

    func setAckTimeout(_ seconds: Double) { ackTimeout = seconds }

    /// Connects and authenticates. `.needsAllowOnTV` means the TV is showing
    /// its Allow prompt; the handshake carries on, and `waitForAllow()` (or
    /// `state`) shows when the user has tapped it.
    func open() async throws -> PairingState {
        if state == .connected || state == .needsAllowOnTV { return state }
        let c = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: UInt16(port))!, using: .tcp)
        conn = c
        state = .connecting
        signed = false
        buffer = Data()
        try await ready(c)
        watchTransport(c)
        send(ADBMessage(command: .cnxn, arg0: Self.version, arg1: Self.maxData, payload: Data("host::\0".utf8)))
        Task { await self.readLoop(c) }
        let limit = timeout
        Task {
            try? await Task.sleep(for: .seconds(limit))
            await self.failOpening(ADBError.unreachable("The TV didn't answer"))
        }
        return try await withCheckedThrowingContinuation { opening = $0 }
    }

    /// Returns once the user has tapped Allow (or the connection failed).
    func waitForAllow() async -> PairingState {
        guard state == .needsAllowOnTV else { return state }
        return await withCheckedContinuation { allowWaiters.append($0) }
    }

    func close() {
        conn?.cancel()
        dropped("closed")
    }

    // MARK: Streams

    /// Everything a service prints until it closes.
    func run(_ service: String, timeout: Double) async throws -> Data {
        let s = stream(service)
        return try await withDeadline(timeout) {
            var out = Data()
            for try await chunk in s { out.append(chunk) }
            return out
        }
    }

    /// A service's output as it arrives; cancelling the consumer closes the stream.
    nonisolated func stream(_ service: String) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { cont in
            Task { await self.start(service, cont) }
        }
    }

    private func start(_ service: String, _ cont: AsyncThrowingStream<Data, Error>.Continuation) {
        guard state == .connected else { cont.finish(throwing: StreamNeverStarted(why: "not connected")); return }
        let local = nextLocal; nextLocal += 1
        let slot = Slot()
        slot.data = cont
        slots[local] = slot
        cont.onTermination = { [weak self] reason in
            if case .cancelled = reason { Task { await self?.closeStream(local) } }
        }
        sendOpen(local, service)
    }

    private func sendOpen(_ local: UInt32, _ service: String) {
        awaitingAck[local] = Date()
        send(ADBMessage(command: .open, arg0: local, arg1: 0, payload: Data((service + "\0").utf8)))
    }

    /// A stream Ember writes into, e.g. "exec:cat > /dev/input/event4".
    func openWritable(_ service: String) async throws -> ADBInputPipe {
        try await openDuplex(service, replies: nil)
    }

    /// Both directions: what Ember writes goes out in order, and what the
    /// service answers arrives on `replies` (the sync protocol needs both).
    func openDuplex(_ service: String, replies: AsyncThrowingStream<Data, Error>.Continuation?) async throws -> NativeInputPipe {
        guard state == .connected else { throw StreamNeverStarted(why: "not connected") }
        let local = nextLocal; nextLocal += 1
        let slot = Slot()
        slot.data = replies
        slots[local] = slot
        sendOpen(local, service)
        try await withCheckedThrowingContinuation { slot.opened = $0 }
        let pipe = NativeInputPipe(connection: self, local: local)
        slot.pipe = pipe
        return pipe
    }

    /// Sends what the pipe has queued, one WRTE at a time: adbd acknowledges
    /// each with OKAY before it takes the next.
    func pump(_ local: UInt32) {
        guard let slot = slots[local], let pipe = slot.pipe, !slot.inFlight, slot.remote != 0 else { return }
        let chunk = pipe.take(max: Int(min(Self.maxData, peerMaxData)))
        guard !chunk.isEmpty else { return }
        slot.inFlight = true
        awaitingAck[local] = Date()
        send(ADBMessage(command: .wrte, arg0: local, arg1: slot.remote, payload: chunk))
    }

    /// True once everything the pipe queued has been sent and acknowledged.
    func drained(_ local: UInt32) throws -> Bool {
        guard let slot = slots[local], let pipe = slot.pipe else { throw ADBError.unreachable("The TV closed the stream") }
        return !slot.inFlight && pipe.queuedCount == 0
    }

    func closeStream(_ local: UInt32) {
        awaitingAck.removeValue(forKey: local)
        guard let slot = slots.removeValue(forKey: local) else { return }
        if slot.remote != 0 { send(ADBMessage(command: .clse, arg0: local, arg1: slot.remote, payload: Data())) }
        slot.pipe?.broke()
    }

    // MARK: Transport

    private func ready(_ c: NWConnection) async throws {
        let once = OnceContinuation<Void>()
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
            once.set(k)
            c.stateUpdateHandler = { s in
                switch s {
                case .ready: once.resume(.success(()))
                case .failed(let e): once.resume(.failure(ADBError.unreachable(e.localizedDescription)))
                // .waiting: no route yet, or iOS is showing its Local Network
                // prompt. Keep waiting; the time limit decides.
                case .cancelled: once.resume(.failure(ADBError.unreachable("cancelled")))
                default: break
                }
            }
            c.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) {
                once.resume(.failure(ADBError.unreachable("TV not reachable")))
            }
        }
    }

    /// After the handshake: a lost path or a dead socket drops the connection
    /// at once, and a TV that stops acknowledging is dropped after ackTimeout.
    private func watchTransport(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self] s in
            switch s {
            case .failed, .waiting, .cancelled:
                Task { await self?.transportLost(c, "The connection to the TV was lost") }
            default: break
            }
        }
        Task { [weak self] in
            while let self, await self.isCurrent(c) {
                try? await Task.sleep(for: .milliseconds(200))
                await self.checkAcks(c)
            }
        }
    }

    private func isCurrent(_ c: NWConnection) -> Bool { conn === c && !isDropped }
    private var isDropped: Bool { if case .unreachable = state { true } else { false } }

    private func checkAcks(_ c: NWConnection) {
        guard conn === c, let oldest = awaitingAck.values.min(), Date().timeIntervalSince(oldest) > ackTimeout else { return }
        transportLost(c, "The TV stopped answering")
    }

    private func transportLost(_ c: NWConnection, _ why: String) {
        guard conn === c, !isDropped else { return }
        c.cancel()
        dropped(why)
    }

    func send(_ m: ADBMessage) {
        conn?.send(content: m.encoded(), completion: .idempotent)
    }

    private func readLoop(_ c: NWConnection) async {
        while true {
            let chunk: Data
            do {
                chunk = try await receive(c)
            } catch {
                if conn === c { dropped(error.localizedDescription) }
                return
            }
            buffer.append(chunk)
            do {
                while let m = try ADBMessage.decode(&buffer) { handle(m) }
            } catch {
                c.cancel()
                if conn === c { dropped(error.localizedDescription) }
                return
            }
        }
    }

    private nonisolated func receive(_ c: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { k in
            c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, done, err in
                if let data, !data.isEmpty { k.resume(returning: data) }
                else if let err { k.resume(throwing: err) }
                else if done { k.resume(throwing: ADBError.unreachable("The TV closed the connection")) }
                else { k.resume(returning: Data()) }
            }
        }
    }

    // MARK: Messages

    private func handle(_ m: ADBMessage) {
        switch m.command {
        case .cnxn:
            if m.arg1 > 0 { peerMaxData = m.arg1 }
            state = .connected
            opening?.resume(returning: .connected); opening = nil
            allowWaiters.forEach { $0.resume(returning: .connected) }; allowWaiters = []
        case .auth where m.arg0 == 1:               // TOKEN
            if !signed, let sig = try? keys.sign(token: m.payload) {
                signed = true
                send(ADBMessage(command: .auth, arg0: 2, arg1: 0, payload: sig))
            } else {
                // The TV doesn't know this key: offer it, and the TV shows Allow.
                send(ADBMessage(command: .auth, arg0: 3, arg1: 0, payload: keys.androidPublicKey(name: ADBKeys.keyName)))
                state = .needsAllowOnTV
                opening?.resume(returning: .needsAllowOnTV); opening = nil
            }
        default:
            route(m)
        }
    }

    /// Stream traffic. For OKAY, WRTE and CLSE, arg0 is adbd's id and arg1 ours.
    private func route(_ m: ADBMessage) {
        guard let slot = slots[m.arg1] else { return }
        switch m.command {
        case .okay:
            awaitingAck.removeValue(forKey: m.arg1)
            slot.remote = m.arg0
            if let k = slot.opened { slot.opened = nil; k.resume() }
            slot.inFlight = false
            pump(m.arg1)
        case .wrte:
            slot.remote = m.arg0
            slot.data?.yield(m.payload)
            send(ADBMessage(command: .okay, arg0: m.arg1, arg1: m.arg0, payload: Data()))
        case .clse:
            awaitingAck.removeValue(forKey: m.arg1)
            slots.removeValue(forKey: m.arg1)
            if slot.remote != 0 { send(ADBMessage(command: .clse, arg0: m.arg1, arg1: slot.remote, payload: Data())) }
            // A CLSE before any OKAY means adbd refused the service.
            slot.opened?.resume(throwing: ADBError.failed("The TV refused that command")); slot.opened = nil
            slot.data?.finish()
            slot.pipe?.broke()
        default:
            break
        }
    }

    private func failOpening(_ e: Error) {
        guard let k = opening else { return }
        opening = nil
        conn?.cancel()
        awaitingAck = [:]
        state = .unreachable("TV didn't answer")
        k.resume(throwing: e)
    }

    private func dropped(_ why: String) {
        state = .unreachable(why)
        awaitingAck = [:]
        for slot in slots.values {
            // A stream the TV never acknowledged never ran: safe to retry elsewhere.
            let e: Error = slot.remote == 0 ? StreamNeverStarted(why: why) : ADBError.unreachable(why)
            slot.opened?.resume(throwing: e); slot.opened = nil
            slot.data?.finish(throwing: e)
            slot.pipe?.broke()
        }
        slots = [:]
        opening?.resume(throwing: ADBError.unreachable(why)); opening = nil
        allowWaiters.forEach { $0.resume(returning: state) }; allowWaiters = []
    }
}

/// Resumes a continuation at most once, from whichever callback gets there first.
final class OnceContinuation<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var k: CheckedContinuation<T, Error>?
    func set(_ k: CheckedContinuation<T, Error>) { lock.withLock { self.k = k } }
    func resume(_ r: Result<T, Error>) {
        let k = lock.withLock { () -> CheckedContinuation<T, Error>? in defer { self.k = nil }; return self.k }
        k?.resume(with: r)
    }
}

/// The command never reached the TV (it wasn't connected, or the TV never
/// acknowledged opening it), so running it again elsewhere is safe.
struct StreamNeverStarted: Error { let why: String }

/// The write side of a long-lived stream (the fast key path). write() never
/// blocks: bytes queue here and go out in order as adbd acknowledges them.
/// If the connection drops, whatever is still queued is thrown away: key
/// presses must never arrive late, into whatever screen is showing by then.
final class NativeInputPipe: ADBInputPipe, @unchecked Sendable {
    private let lock = NSLock()
    private var chunks: [Data] = []
    private var head = 0
    private var queued = 0
    private var broken = false
    private weak var connection: ADBConnection?
    private let local: UInt32

    init(connection: ADBConnection, local: UInt32) {
        self.connection = connection
        self.local = local
    }

    var queuedCount: Int { lock.withLock { queued } }
    var isBroken: Bool { lock.withLock { broken } }

    func write(_ d: Data) throws {
        try lock.withLock {
            if broken { throw ADBError.unreachable("The TV closed the input stream") }
            chunks.append(d)
            queued += d.count
        }
        let c = connection, id = local
        Task { await c?.pump(id) }
    }

    func close() {
        let c = connection, id = local
        Task { await c?.closeStream(id) }
    }

    /// Up to `max` bytes off the front, without copying what stays queued.
    func take(max: Int) -> Data {
        lock.withLock {
            var out = Data()
            while out.count < max, head < chunks.count {
                let c = chunks[head]
                let n = Swift.min(max - out.count, c.count)
                out.append(c.prefix(n))
                if n == c.count { head += 1 } else { chunks[head] = c.dropFirst(n) }
            }
            queued -= out.count
            if head > 64, head * 2 > chunks.count { chunks.removeFirst(head); head = 0 }
            return out
        }
    }

    func broke() {
        lock.withLock {
            broken = true
            chunks = []; head = 0; queued = 0
        }
    }
}

/// Runs `op`, giving up with ADBError.timedOut after `seconds`.
func withDeadline<T: Sendable>(_ seconds: Double, _ op: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await op() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw ADBError.timedOut(seconds: seconds)
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
