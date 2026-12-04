import Foundation

/// The TV's screen as a live H.264 stream, through `screenrecord`.
/// screenrecord stops at its time limit (Fire OS caps it at 180 s), so the
/// stream restarts it until the consumer stops listening.
public final class ScreenStream: Sendable {
    public typealias Probe = @Sendable () async -> Bool

    let runner: ADBRunner
    let address: DeviceAddress
    let size: String
    let bitRate: Int
    let retryDelay: Double
    let healthEvery: Double
    let probe: Probe?

    /// `probe` answers "is the TV still there?". It runs every `healthEvery`
    /// seconds, because a TV that drops off Wi-Fi looks exactly like a
    /// still screen: no bytes.
    public init(runner: ADBRunner, address: DeviceAddress, size: String = "1280x720", bitRate: Int = 4_000_000,
                retryDelay: Double = 0.5, healthEvery: Double = 5, probe: Probe? = nil) {
        self.runner = runner
        self.address = address
        self.size = size
        self.bitRate = bitRate
        self.retryDelay = retryDelay
        self.healthEvery = healthEvery
        self.probe = probe
    }

    static let maxEmptyRuns = 3

    var args: [String] {
        ["-s", address.serial, "exec-out", "screenrecord", "--output-format=h264",
         "--size", size, "--bit-rate", String(bitRate), "--time-limit", "170", "-"]
    }

    public func nalUnits() -> AsyncThrowingStream<NALUnit, Error> {
        let (stream, continuation) = AsyncThrowingStream<NALUnit, Error>.makeStream()
        let unreachable = ADBError.unreachable("TV stopped answering")
        let health = probe.map { probe in
            Task { [healthEvery] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(healthEvery))
                    if Task.isCancelled { return }
                    if await !probe() {
                        continuation.finish(throwing: unreachable)
                        return
                    }
                }
            }
        }
        let task = Task { [runner, args, probe, retryDelay] in
            do {
                var emptyRuns = 0
                while !Task.isCancelled {
                    let assembler = NALAssembler(continuation)
                    for try await chunk in runner.stream(args) {
                        await assembler.feed(chunk)
                    }
                    await assembler.flush()
                    guard await assembler.pictures == 0 else {
                        emptyRuns = 0
                        continue
                    }
                    // No pictures: either the TV is gone or it refuses
                    // screenrecord (Fire OS still prints a debug line, so
                    // counting bytes isn't enough).
                    if let probe, await !probe() { throw unreachable }
                    emptyRuns += 1
                    if emptyRuns >= Self.maxEmptyRuns {
                        throw ADBError.failed("This TV doesn't allow screen streaming.")
                    }
                    try await Task.sleep(for: .seconds(retryDelay * Double(1 << (emptyRuns - 1))))
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in
            task.cancel()
            health?.cancel()
        }
        return stream
    }
}

/// Parses one screenrecord run. A unit normally ends when the next one
/// starts, but screenrecord only sends frames when the picture changes, so
/// on a still screen the last frame would wait forever. When no bytes have
/// arrived for `quiet`, whatever is buffered goes out as a complete unit.
private actor NALAssembler {
    static let quiet: Duration = .milliseconds(30)

    private var parser = H264Parser()
    private var generation = 0
    private(set) var pictures = 0
    private let continuation: AsyncThrowingStream<NALUnit, Error>.Continuation

    init(_ continuation: AsyncThrowingStream<NALUnit, Error>.Continuation) {
        self.continuation = continuation
    }

    private func emit(_ units: [NALUnit]) {
        for unit in units {
            if unit.type == 1 || unit.type == 5 { pictures += 1 }
            continuation.yield(unit)
        }
    }

    func feed(_ chunk: Data) {
        generation += 1
        emit(parser.feed(chunk))
        let mine = generation
        Task {
            try? await Task.sleep(for: Self.quiet)
            self.flushIfQuiet(since: mine)
        }
    }

    func flush() {
        generation += 1
        emit(parser.flush())
    }

    private func flushIfQuiet(since mine: Int) {
        guard generation == mine else { return }
        emit(parser.flush())
    }
}
