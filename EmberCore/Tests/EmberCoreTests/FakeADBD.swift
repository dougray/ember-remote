import Foundation
import Network
import Security
@testable import EmberCore

/// A tiny adbd on 127.0.0.1 for tests: real ADB framing, real signature
/// checks, scripted services. Each accepted connection gets its own state.
final class FakeADBD: @unchecked Sendable {
    let listener: NWListener
    private let q = DispatchQueue(label: "fake-adbd")
    private let lock = NSLock()
    /// A public key adbd already trusts.
    var trusted: SecKey?
    /// Tap "Allow" this long after a new key is offered; nil = nobody taps.
    var allowAfter: Double? = 0.2
    /// service ("shell:echo hi", "exec:screencap") → what it prints.
    var services: [String: Data] = [:]
    /// Bytes per WRTE when answering a service.
    var chunk = 4096
    /// Delay before each OKAY that acknowledges our WRTE (a slow TV or link).
    var okayDelay: Double = 0
    /// Services (by prefix) that open but never finish, like a command that hangs.
    var hangPrefixes: [String] = []
    private var _accepted = 0
    /// How many TCP connections the fake has accepted.
    var accepted: Int { lock.withLock { _accepted } }
    /// Answers services the table doesn't (e.g. shell commands with a temp path in them).
    var responder: (@Sendable (String) -> Data?)?
    /// Sync: files pushed, the sizes of their DATA packets, and a reply to force.
    var syncFailure: String?
    private var _pushed: [String: (data: Data, mode: UInt32, packets: [Int])] = [:]
    func pushed(_ path: String) -> (data: Data, mode: UInt32, packets: [Int])? { lock.withLock { _pushed[path] } }
    private var _shellLog: [String] = []
    var shellLog: [String] { lock.withLock { _shellLog } }
    private var _offeredKey: String?
    private var _written: [String: Data] = [:]
    private var conns: [NWConnection] = []
    var offeredKey: String? { lock.withLock { _offeredKey } }
    func written(_ service: String) -> Data { lock.withLock { _written[service] ?? Data() } }

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] c in self?.accept(c) }
        listener.start(queue: q)
    }

    var port: Int { Int(listener.port?.rawValue ?? 0) }
    func waitReady() async { while port == 0 { try? await Task.sleep(for: .milliseconds(10)) } }

    /// Existing connections stop answering anything (the TCP connection stays
    /// up, like a socket that died while the phone slept); new ones are normal.
    func silenceExisting() { q.sync { sessions.forEach { $0.silent = true } } }
    private var sessions: [Session] = []

    /// Kills every open connection, like the phone going to sleep.
    func dropAll() { q.sync { conns.forEach { $0.cancel() }; conns = [] } }
    func stop() { listener.cancel(); dropAll() }

    private final class Session {
        var buf = Data()
        var token = Data(repeating: 0x5a, count: 20)
        var authed = false
        var nextRemote: UInt32 = 100
        var open: [UInt32: (local: UInt32, service: String)] = [:]   // remote id → client's id
        var pending: [UInt32: [Data]] = [:]                          // chunks waiting for OKAY
        var sync: [UInt32: Data] = [:]                               // sync bytes not yet parsed
        var syncFile: (path: String, mode: UInt32, data: Data, packets: [Int])?
        var silent = false
    }

    private func accept(_ c: NWConnection) {
        conns.append(c)
        lock.withLock { _accepted += 1 }
        let s = Session()
        sessions.append(s)
        c.start(queue: q)
        read(c, s)
    }

    private func send(_ c: NWConnection, _ m: ADBMessage) { c.send(content: m.encoded(), completion: .idempotent) }

    private func read(_ c: NWConnection, _ s: Session) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, err in
            guard let self else { return }
            if let data { s.buf.append(data) }
            while let m = try? ADBMessage.decode(&s.buf) { if !s.silent { self.handle(c, s, m) } }
            if !done, err == nil { self.read(c, s) }
        }
    }

    private func handle(_ c: NWConnection, _ s: Session, _ m: ADBMessage) {
        switch m.command {
        case .cnxn:
            send(c, ADBMessage(command: .auth, arg0: 1, arg1: 0, payload: s.token))
        case .auth where m.arg0 == 2:
            if let k = trusted, verify(k, s.token, m.payload) { connected(c, s) }
            else { send(c, ADBMessage(command: .auth, arg0: 1, arg1: 0, payload: s.token)) }
        case .auth where m.arg0 == 3:
            lock.withLock { _offeredKey = String(decoding: m.payload, as: UTF8.self) }
            if let after = allowAfter { q.asyncAfter(deadline: .now() + after) { self.connected(c, s) } }
        case .open where s.authed:
            let service = String(decoding: m.payload.prefix { $0 != 0 }, as: UTF8.self)
            let remote = s.nextRemote; s.nextRemote += 1
            s.open[remote] = (m.arg0, service)
            send(c, ADBMessage(command: .okay, arg0: remote, arg1: m.arg0, payload: Data()))
            if service.hasPrefix("exec:cat > ") { return }        // a writable stream: just collect
            if service == "sync:" { s.sync[remote] = Data(); return }
            if service.hasPrefix("shell:") { lock.withLock { _shellLog.append(service) } }
            if hangPrefixes.contains(where: { service.hasPrefix($0) }) { return }   // opened, never finishes
            let body = services[service] ?? responder?(service) ?? Data()
            s.pending[remote] = stride(from: 0, to: body.count, by: chunk).map { body.subdata(in: $0..<min(body.count, $0 + chunk)) }
            pump(c, s, remote)
        case .okay:
            pump(c, s, m.arg1)
        case .wrte:
            if let o = s.open[m.arg1] { lock.withLock { _written[o.service, default: Data()].append(m.payload) } }
            let ack = ADBMessage(command: .okay, arg0: m.arg1, arg1: m.arg0, payload: Data())
            if okayDelay > 0 { q.asyncAfter(deadline: .now() + okayDelay) { self.send(c, ack) } } else { send(c, ack) }
            if s.sync[m.arg1] != nil { s.sync[m.arg1]!.append(m.payload); syncPackets(c, s, m.arg1) }
        case .clse:
            s.open.removeValue(forKey: m.arg1)
        default:
            break
        }
    }

    /// The sync protocol inside a stream: SEND path,mode / DATA… / DONE, then OKAY or FAIL.
    private func syncPackets(_ c: NWConnection, _ s: Session, _ remote: UInt32) {
        guard let local = s.open[remote]?.local else { return }
        while var buf = s.sync[remote], buf.count >= 8 {
            let id = String(decoding: buf.prefix(4), as: UTF8.self)
            let n = Int(buf.subdata(in: (buf.startIndex + 4)..<(buf.startIndex + 8)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian)
            let bodyLen = (id == "DONE" || id == "QUIT") ? 0 : n
            guard buf.count >= 8 + bodyLen else { return }
            let body = buf.subdata(in: (buf.startIndex + 8)..<(buf.startIndex + 8 + bodyLen))
            buf = Data(buf.dropFirst(8 + bodyLen)); s.sync[remote] = buf
            switch id {
            case "SEND":
                let spec = String(decoding: body, as: UTF8.self)
                let comma = spec.lastIndex(of: ",")!
                s.syncFile = (String(spec[..<comma]), UInt32(spec[spec.index(after: comma)...])!, Data(), [])
            case "DATA":
                s.syncFile?.data.append(body); s.syncFile?.packets.append(body.count)
            case "DONE":
                let reply: Data
                if let why = syncFailure {
                    var r = Data("FAIL".utf8); withUnsafeBytes(of: UInt32(why.utf8.count).littleEndian) { r.append(contentsOf: $0) }
                    reply = r + Data(why.utf8)
                } else {
                    if let f = s.syncFile { lock.withLock { _pushed[f.path] = (f.data, f.mode, f.packets) } }
                    reply = Data("OKAY".utf8) + Data(count: 4)
                }
                send(c, ADBMessage(command: .wrte, arg0: remote, arg1: local, payload: reply))
            default:
                break  // QUIT: the client closes the stream next
            }
        }
    }

    /// One chunk per OKAY, as adbd does; CLSE once everything is sent.
    private func pump(_ c: NWConnection, _ s: Session, _ remote: UInt32) {
        guard let o = s.open[remote], var queue = s.pending[remote] else { return }
        if queue.isEmpty {
            s.pending.removeValue(forKey: remote)
            send(c, ADBMessage(command: .clse, arg0: remote, arg1: o.local, payload: Data()))
            return
        }
        let next = queue.removeFirst()
        s.pending[remote] = queue
        send(c, ADBMessage(command: .wrte, arg0: remote, arg1: o.local, payload: next))
    }

    private func connected(_ c: NWConnection, _ s: Session) {
        s.authed = true
        send(c, ADBMessage(command: .cnxn, arg0: 0x0100_0001, arg1: 256 * 1024, payload: Data("device::ro.product.name=fake;\0".utf8)))
    }

    private func verify(_ k: SecKey, _ token: Data, _ sig: Data) -> Bool {
        SecKeyVerifySignature(k, .rsaSignatureDigestPKCS1v15SHA1, token as CFData, sig as CFData, nil)
    }
}
