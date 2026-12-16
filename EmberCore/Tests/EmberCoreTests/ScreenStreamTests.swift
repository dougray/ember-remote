import Foundation
import Testing
@testable import EmberCore

/// Streams scripted chunks for each `stream` call.
final class FakeStreamingRunner: ADBRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var outputs: [[Data]]
    private let stall: Bool
    private(set) var invocations: [[String]] = []

    /// `stall`: after the chunks, stay open without finishing, like
    /// screenrecord on a screen that isn't changing.
    init(outputs: [[Data]], stall: Bool = false) {
        self.outputs = outputs
        self.stall = stall
    }

    func run(_ args: [String], timeout: Double) async throws -> ADBResult {
        throw ADBError.failed("not used")
    }

    func stream(_ args: [String]) -> AsyncThrowingStream<Data, Error> {
        let chunks: [Data] = lock.withLock {
            invocations.append(args)
            return outputs.isEmpty ? [] : outputs.removeFirst()
        }
        let stall = self.stall
        return AsyncThrowingStream { c in
            for chunk in chunks { c.yield(chunk) }
            if !stall { c.finish() }
        }
    }
}

@Suite struct ScreenStreamTests {
    let tv = DeviceAddress(host: "192.0.2.10")
    let expectedArgs = ["-s", "192.0.2.10:5555", "exec-out", "screenrecord", "--output-format=h264",
                        "--size", "1280x720", "--bit-rate", "4000000", "--time-limit", "170", "-"]

    @Test func restartsWhenScreenrecordStops() async throws {
        let clip = Fixture.data("sample.h264")
        let perRun = { var p = H264Parser(); return (p.feed(clip) + p.flush()).count }()
        let runner = FakeStreamingRunner(outputs: [[clip], [clip], [clip]])
        var seen = 0
        for try await _ in ScreenStream(runner: runner, address: tv).nalUnits() {
            seen += 1
            if seen == perRun * 2 { break }
        }
        #expect(seen == perRun * 2)
        #expect(runner.invocations.count >= 2)
        #expect(runner.invocations.allSatisfy { $0 == expectedArgs })
    }

    @Test func lastFrameArrivesWhenScreenIsStill() async throws {
        let frame = Data([0, 0, 0, 1, 0x67, 0xAA, 0, 0, 0, 1, 0x68, 0xBB, 0, 0, 0, 1, 0x65, 0xCC, 0xDD])
        let runner = FakeStreamingRunner(outputs: [[frame]], stall: true)
        let seen = TypeList()
        let collector = Task {
            for try await unit in ScreenStream(runner: runner, address: tv).nalUnits() {
                seen.add(unit.type)
            }
        }
        await eventually { seen.all.count >= 3 }
        collector.cancel()
        _ = try? await collector.value
        #expect(seen.all == [7, 8, 5])
    }

    @Test func runsWithoutPicturesGiveUpWithBackoff() async {
        // Fire OS prints a debug line even when screenrecord fails, so bytes
        // arrive but no pictures.
        let junk = Data("Init wrapper sys mutex successful. Pid:1\n".utf8)
        let runner = FakeStreamingRunner(outputs: [[junk], [junk], [junk], [junk]])
        await #expect(throws: ADBError.failed("This TV doesn't allow screen streaming.")) {
            for try await _ in ScreenStream(runner: runner, address: tv, retryDelay: 0.01).nalUnits() {}
        }
        #expect(runner.invocations.count == 3)
    }

    @Test func unreachableTVIsNotCalledUnsupported() async {
        let runner = FakeStreamingRunner(outputs: [[], [], []])
        await #expect(throws: ADBError.unreachable("TV stopped answering")) {
            for try await _ in ScreenStream(runner: runner, address: tv, retryDelay: 0.01,
                                            probe: { false }).nalUnits() {}
        }
    }

    @Test func healthCheckEndsAFrozenStream() async {
        let frame = Data([0, 0, 0, 1, 0x67, 0xAA, 0, 0, 0, 1, 0x68, 0xBB, 0, 0, 0, 1, 0x65, 0xCC])
        let runner = FakeStreamingRunner(outputs: [[frame]], stall: true)
        let probe = ProbeScript([true, false])
        let start = Date()
        await #expect(throws: ADBError.unreachable("TV stopped answering")) {
            for try await _ in ScreenStream(runner: runner, address: tv, healthEvery: 0.05,
                                            probe: { await probe.next() }).nalUnits() {}
        }
        #expect(Date().timeIntervalSince(start) < 10)   // it ends at all: the stream stalls for ever
    }

    @Test func defaultRunnerStreamIsUnsupported() async {
        await #expect(throws: ADBError.self) {
            for try await _ in FakeADBRunner().stream(["x"]) {}
        }
    }
}

final class TypeList: @unchecked Sendable {
    private let lock = NSLock()
    private var types: [UInt8] = []
    func add(_ t: UInt8) { lock.withLock { types.append(t) } }
    var all: [UInt8] { lock.withLock { types } }
}

actor ProbeScript {
    var answers: [Bool]
    init(_ a: [Bool]) { answers = a }
    func next() -> Bool { answers.isEmpty ? false : answers.removeFirst() }
}
