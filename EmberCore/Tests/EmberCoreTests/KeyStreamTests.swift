import Foundation
import Testing
@testable import EmberCore

final class FakeInputPipe: ADBInputPipe, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var written = Data()
    var failWrites = false
    private(set) var closed = false
    func write(_ d: Data) throws {
        try lock.withLock {
            if failWrites { throw ADBError.failed("broken pipe") }
            written.append(d)
        }
    }
    func close() { lock.withLock { closed = true } }
}

/// FakeADBRunner that also hands out input pipes.
final class PipeRunner: ADBRunner, @unchecked Sendable {
    let inner = FakeADBRunner()
    let pipe = FakeInputPipe()
    private(set) var opened: [[String]] = []
    func run(_ args: [String], timeout: Double) async throws -> ADBResult { try await inner.run(args, timeout: timeout) }
    func openInput(_ args: [String]) throws -> ADBInputPipe {
        opened.append(args)
        return pipe
    }
}

@Suite struct KeyStreamTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    func shell(_ c: String) -> [String] { ["-s", "192.0.2.10:5555", "shell", c] }

    @Test func encodes32BitInputEvents() {
        let d = InputEvent.encode(type: 1, code: 172, value: 1, size: 16)
        #expect(d.count == 16)
        #expect([UInt8](d) == [0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 172, 0, 1, 0, 0, 0])
    }

    @Test func encodes64BitInputEvents() {
        let d = InputEvent.encode(type: 1, code: 353, value: 0, size: 24)
        #expect(d.count == 24)
        #expect([UInt8](d)[16...] == [1, 0, 0x61, 0x01, 0, 0, 0, 0])
    }

    @Test func keyPressIsDownSynUpSyn() {
        let d = InputEvent.press(code: 106, size: 16)
        #expect(d.count == 64)
        let fields = stride(from: 0, to: 64, by: 16).map { o in (d.u16(o + 8), d.u16(o + 10), d.u32(o + 12)) }
        #expect(fields.map(\.0) == [1, 0, 1, 0])
        #expect(fields.map(\.1) == [106, 0, 106, 0])
        #expect(fields.map(\.2) == [1, 0, 0, 0])
    }

    func setup() -> PipeRunner {
        let r = PipeRunner()
        r.inner.always(shell(InputDevices.command), Fixture.text("getevent-pl.txt"))
        r.inner.always(shell("getprop ro.product.cpu.abi"), "armeabi-v7a\n")
        return r
    }

    @Test func pressesGoThroughOneOpenStream() async throws {
        let r = setup()
        let remote = RemoteController(client: ADBClient(runner: r), address: tv)
        try await remote.press(.right)
        try await remote.press(.left)
        #expect(r.opened == [["-s", "192.0.2.10:5555", "exec-in", "cat > /dev/input/event4"]])
        #expect(r.pipe.written == InputEvent.press(code: 106, size: 16) + InputEvent.press(code: 105, size: 16))
        #expect(r.inner.calls.allSatisfy { !$0.last!.hasPrefix("sendevent") && !$0.last!.hasPrefix("input") })
    }

    @Test func brokenStreamFallsBackToSendevent() async throws {
        let r = setup()
        r.pipe.failWrites = true
        r.inner.always(shell("sendevent /dev/input/event4 1 172 1; sendevent /dev/input/event4 0 0 0; sendevent /dev/input/event4 1 172 0; sendevent /dev/input/event4 0 0 0"))
        try await RemoteController(client: ADBClient(runner: r), address: tv).press(.home)
        #expect(r.inner.calls.last!.last!.hasPrefix("sendevent"))
        #expect(r.pipe.closed)
    }
}
