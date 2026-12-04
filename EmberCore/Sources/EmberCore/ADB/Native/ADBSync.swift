import Foundation

/// ADB's file-transfer protocol, inside a "sync:" stream: SEND path,mode,
/// DATA chunks of at most 64 KB, DONE with a timestamp; the TV answers
/// OKAY or FAIL with a reason.
enum ADBSync {
    static let maxChunk = 64 * 1024

    /// `stallTimeout`: how long the copy may go without any progress (the
    /// whole copy can take minutes for a big APK on a slow Wi-Fi link).
    static func push(_ data: Data, to path: String, mode: UInt32 = 0o644, on c: ADBConnection,
                     stallTimeout: Double = 15) async throws {
        var replies: AsyncThrowingStream<Data, Error>.Continuation!
        let incoming = AsyncThrowingStream<Data, Error> { replies = $0 }
        let pipe = try await c.openDuplex("sync:", replies: replies)
        defer { pipe.close() }
        try pipe.write(packet("SEND", body: Data("\(path),\(0o100000 | mode)".utf8)))
        var offset = 0
        while offset < data.count {
            let end = min(data.count, offset + maxChunk)
            try pipe.write(packet("DATA", body: data.subdata(in: offset..<end)))
            offset = end
            // Keep only a few chunks queued: memory stays small, and a stall shows.
            try await waitForProgress(pipe, until: { $0 <= 4 * maxChunk }, stallTimeout: stallTimeout)
        }
        try pipe.write(packet("DONE", length: UInt32(Date().timeIntervalSince1970)))
        try await waitForProgress(pipe, until: { $0 == 0 }, stallTimeout: stallTimeout)
        // One iterator for the whole reply: OKAY (8 bytes) or FAIL + length + reason.
        let reply = try await withDeadline(30) {
            var it = incoming.makeAsyncIterator()
            var reply = Data()
            func need(_ n: Int) async throws {
                while reply.count < n {
                    guard let chunk = try await it.next() else { throw ADBError.failed("The TV didn't confirm the copy") }
                    reply.append(chunk)
                }
            }
            try await need(8)
            if String(decoding: reply.prefix(4), as: UTF8.self) == "FAIL" { try await need(8 + Int(word(reply, 4))) }
            return reply
        }
        switch String(decoding: reply.prefix(4), as: UTF8.self) {
        case "OKAY":
            try pipe.write(packet("QUIT", length: 0))
        case "FAIL":
            throw ADBError.failed(String(decoding: reply.dropFirst(8).prefix(Int(word(reply, 4))), as: UTF8.self))
        default:
            throw ADBError.failed("The TV didn't confirm the copy")
        }
    }

    /// Waits until the pipe's queue satisfies `done`, failing if nothing moves for `stallTimeout`.
    private static func waitForProgress(_ pipe: NativeInputPipe, until done: (Int) -> Bool, stallTimeout: Double) async throws {
        var last = pipe.queuedCount, since = Date()
        while !done(pipe.queuedCount) {
            if pipe.isBroken { throw ADBError.unreachable("The TV closed the connection during the copy") }
            try await Task.sleep(for: .milliseconds(10))
            let now = pipe.queuedCount
            if now != last { last = now; since = Date() }
            if Date().timeIntervalSince(since) > stallTimeout { throw ADBError.timedOut(seconds: stallTimeout) }
        }
    }

    /// `id`, then a little-endian length (or, for DONE/QUIT, a number), then the body.
    static func packet(_ id: String, body: Data) -> Data {
        packet(id, length: UInt32(body.count)) + body
    }

    static func packet(_ id: String, length: UInt32) -> Data {
        var d = Data(id.utf8)
        withUnsafeBytes(of: length.littleEndian) { d.append(contentsOf: $0) }
        return d
    }

    fileprivate static func word(_ d: Data, _ at: Int) -> UInt32 {
        var w: UInt32 = 0
        for b in 0..<4 { w |= UInt32(d[d.startIndex + at + b]) << (8 * b) }
        return w
    }
}
