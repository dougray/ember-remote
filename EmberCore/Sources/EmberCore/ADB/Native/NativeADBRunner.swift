import Foundation

/// An ADBRunner that speaks the ADB protocol itself, for devices that can't
/// run the `adb` program (iPhone). It answers the same argument lists the
/// Mac's adb does, so ADBClient and everything above it are unchanged.
public struct NativeADBRunner: ADBRunner {
    let pool: Pool

    public init(keys: ADBKeys) {
        pool = Pool(keys: keys, ackTimeout: 3)
    }

    init(keys: ADBKeys, ackTimeout: Double) {
        pool = Pool(keys: keys, ackTimeout: ackTimeout)
    }

    /// `shell:` (protocol v1) has no exit status, so the command prints its
    /// own after a record separator (0x1E), which the runner strips.
    static func shellService(_ command: String) -> String {
        "shell:\(command)\nprintf '\\036%d' $?"
    }

    public func run(_ args: [String], timeout: Double) async throws -> ADBResult {
        switch args.first {
        case "connect":
            guard args.count == 2 else { break }
            do {
                _ = try await pool.connection(args[1], timeout: timeout, requireAuthorized: false)
                return ADBResult(stdout: Data("connected to \(args[1])\n".utf8), stderr: "", exitCode: 0)
            } catch {
                let why = (error as? ADBError)?.userMessage ?? error.localizedDescription
                return ADBResult(stdout: Data("failed to connect to \(args[1]): \(why)\n".utf8), stderr: "", exitCode: 1)
            }
        case "devices":
            return ADBResult(stdout: Data(await pool.devicesListing().utf8), stderr: "", exitCode: 0)
        case "-s" where args.count == 3 && args[2] == "get-state":
            // A real round trip, so a socket that died silently counts as gone;
            // one reconnect first, so a phone back from sleep isn't "not found".
            if await pool.isAlive(args[1], timeout: min(timeout, 3)) {
                return ADBResult(stdout: Data("device\n".utf8), stderr: "", exitCode: 0)
            }
            await pool.forget(args[1])
            if (try? await pool.connection(args[1], timeout: min(timeout, 3), requireAuthorized: true)) != nil,
               await pool.isAlive(args[1], timeout: min(timeout, 3)) {
                return ADBResult(stdout: Data("device\n".utf8), stderr: "", exitCode: 0)
            }
            return ADBResult(stdout: Data(), stderr: "error: device '\(args[1])' not found", exitCode: 1)
        case "-s" where args.count >= 3 && args[2] == "install":
            // Never retried: a half-done copy is cleaned up and the error shown.
            let c = try await Self.unwrap { try await pool.connection(args[1], timeout: 5, requireAuthorized: true) }
            return try await Self.unwrap { try await Self.install(args.last ?? "", on: c, timeout: timeout) }
        case "-s" where args.count >= 3:
            let serial = args[1], rest = Array(args[2...])
            return try await retryingOnce(serial, timeout: timeout) { c in
                switch rest.first {
                case "shell":
                    let raw = try await c.run(Self.shellService(rest.dropFirst().joined(separator: " ")), timeout: timeout)
                    return Self.splitExitStatus(raw)
                case "exec-out":
                    let out = try await c.run("exec:" + rest.dropFirst().joined(separator: " "), timeout: timeout)
                    return ADBResult(stdout: out, stderr: "", exitCode: 0)
                default:
                    throw ADBError.failed("Not supported on this device: \(rest.first ?? "")")
                }
            }
        default:
            break
        }
        throw ADBError.failed("Not supported on this device: \(args.joined(separator: " "))")
    }

    public func stream(_ args: [String]) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { cont in
            let task = Task {
                guard args.count >= 4, args[0] == "-s", args[2] == "exec-out" else {
                    cont.finish(throwing: ADBError.failed("Not supported on this device")); return
                }
                do {
                    let c = try await pool.connection(args[1], timeout: 5, requireAuthorized: true)
                    for try await chunk in c.stream("exec:" + args[3...].joined(separator: " ")) { cont.yield(chunk) }
                    cont.finish()
                } catch let e as StreamNeverStarted {
                    cont.finish(throwing: ADBError.unreachable(e.why))
                } catch {
                    cont.finish(throwing: error)
                }
            }
            cont.onTermination = { _ in task.cancel() }
        }
    }

    /// Returns at once; the stream opens in the background and writes queue
    /// until it's ready. If it can't open, the next write throws, and
    /// ADBClient falls back to its slower key path.
    public func openInput(_ args: [String]) throws -> ADBInputPipe {
        guard args.count >= 4, args[0] == "-s", args[2] == "exec-in" else { throw ADBError.failed("Not supported on this device") }
        let pipe = DeferredPipe()
        let serial = args[1], service = "exec:" + args[3...].joined(separator: " ")
        Task {
            do {
                let c = try await pool.connection(serial, timeout: 5, requireAuthorized: true)
                pipe.attach(try await c.openWritable(service))
            } catch {
                pipe.fail()
            }
        }
        return pipe
    }

    /// A socket that died while the phone slept answers with an error or not
    /// at all. Retry, on a fresh connection, only a command the TV never
    /// acknowledged: one that may have run (a key press, typed text) is never
    /// sent twice.
    private func retryingOnce(_ serial: String, timeout: Double,
                              _ body: @escaping @Sendable (ADBConnection) async throws -> ADBResult) async throws -> ADBResult {
        do {
            return try await body(try await pool.connection(serial, timeout: timeout, requireAuthorized: true))
        } catch is StreamNeverStarted {
            await pool.forget(serial)
            return try await Self.unwrap { try await body(try await pool.connection(serial, timeout: timeout, requireAuthorized: true)) }
        }
    }

    /// StreamNeverStarted is internal; callers see "TV not reachable".
    static func unwrap<T>(_ op: () async throws -> T) async throws -> T {
        do { return try await op() } catch let e as StreamNeverStarted { throw ADBError.unreachable(e.why) }
    }

    /// Copies the APK to the TV, installs it with pm, and removes the copy.
    /// pm's own "Success" / "Failure [...]" is the result, as with adb.
    static func install(_ path: String, on c: ADBConnection, timeout: Double) async throws -> ADBResult {
        let apk = try Data(contentsOf: URL(fileURLWithPath: path))
        let remote = "/data/local/tmp/ember-\(UUID().uuidString).apk"
        do {
            try await ADBSync.push(apk, to: remote, on: c)
            let result = splitExitStatus(try await c.run(shellService("pm install -r \(remote)"), timeout: timeout))
            _ = try? await c.run(shellService("rm -f \(remote)"), timeout: 10)
            return result
        } catch {
            _ = try? await c.run(shellService("rm -f \(remote)"), timeout: 10)   // don't leave a partial copy
            throw error
        }
    }

    static func splitExitStatus(_ raw: Data) -> ADBResult {
        guard let sep = raw.lastIndex(of: 0x1E),
              let code = Int32(String(decoding: raw[(sep + 1)...], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
        else { return ADBResult(stdout: raw, stderr: "", exitCode: 0) }
        return ADBResult(stdout: Data(raw[..<sep]), stderr: "", exitCode: code)
    }

    /// One connection per TV, reused while it's alive. Callers that arrive
    /// while it's opening wait for that same attempt (one handshake, one
    /// Allow prompt).
    actor Pool {
        let keys: ADBKeys
        let ackTimeout: Double
        private var connections: [String: ADBConnection] = [:]
        private var opening: [String: Task<ADBConnection, Error>] = [:]

        init(keys: ADBKeys, ackTimeout: Double) {
            self.keys = keys
            self.ackTimeout = ackTimeout
        }

        func connection(_ serial: String, timeout: Double, requireAuthorized: Bool) async throws -> ADBConnection {
            let c: ADBConnection
            if let pending = opening[serial] {
                c = try await pending.value
            } else if let existing = connections[serial], await Self.usable(existing) {
                c = existing
            } else {
                guard let a = DeviceAddress(parsing: serial) else { throw ADBError.failed("Bad TV address: \(serial)") }
                // Recorded before any await, so a caller arriving meanwhile joins this attempt.
                let stale = connections.removeValue(forKey: serial)
                let fresh = ADBConnection(host: a.host, port: a.port, keys: keys, timeout: min(timeout, 5), ackTimeout: ackTimeout)
                let task = Task { await stale?.close(); _ = try await fresh.open(); return fresh }
                opening[serial] = task
                defer { opening.removeValue(forKey: serial) }
                c = try await task.value
                connections[serial] = c
            }
            if requireAuthorized, await c.state == .needsAllowOnTV { throw ADBError.unauthorized }
            return c
        }

        private static func usable(_ c: ADBConnection) async -> Bool {
            let s = await c.state
            return s == .connected || s == .needsAllowOnTV
        }

        func isAlive(_ serial: String, timeout: Double) async -> Bool {
            guard let c = connections[serial], await c.state == .connected else { return false }
            return (try? await c.run(NativeADBRunner.shellService("true"), timeout: timeout)) != nil
        }

        func forget(_ serial: String) async {
            await connections.removeValue(forKey: serial)?.close()
        }

        func devicesListing() async -> String {
            var lines = ["List of devices attached"]
            for (serial, c) in connections.sorted(by: { $0.key < $1.key }) {
                switch await c.state {
                case .connected: lines.append("\(serial)\tdevice")
                case .needsAllowOnTV: lines.append("\(serial)\tunauthorized")
                case .connecting: lines.append("\(serial)\tconnecting")
                default: lines.append("\(serial)\toffline")
                }
            }
            return lines.joined(separator: "\n") + "\n"
        }
    }
}

/// openInput's pipe: queues writes until the real stream is open.
final class DeferredPipe: ADBInputPipe, @unchecked Sendable {
    private let lock = NSLock()
    private var real: ADBInputPipe?
    private var queued: [Data] = []
    private var failed = false
    private var closed = false

    // The real pipe's write only queues (it never blocks), so it's safe to
    // call under the lock, and that keeps every byte in order.
    func write(_ d: Data) throws {
        try lock.withLock {
            if failed { throw ADBError.unreachable("Couldn't open the key stream") }
            if let real { try real.write(d) } else { queued.append(d) }
        }
    }

    func close() {
        let r = lock.withLock { closed = true; return real }
        r?.close()
    }

    func attach(_ pipe: ADBInputPipe) {
        let wasClosed = lock.withLock { () -> Bool in
            real = pipe
            for d in queued { try? pipe.write(d) }
            queued = []
            return closed
        }
        if wasClosed { pipe.close() }
    }

    func fail() { lock.withLock { failed = true; queued = [] } }
}
