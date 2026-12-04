#if os(macOS)
import Foundation

/// Runs the real `adb` binary as a child process.
public struct ProcessADBRunner: ADBRunner {
    private let adbPath: String?

    /// `adbPath` nil means locate it: `$EMBER_ADB`, then `PATH`, then the
    /// usual Homebrew locations. GUI apps don't inherit the shell's PATH, so
    /// the Homebrew fallbacks matter.
    public init(adbPath: String? = nil,
                env: [String: String] = ProcessInfo.processInfo.environment,
                fileExists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) {
        self.adbPath = adbPath ?? Self.locateADB(env: env, fileExists: fileExists)
    }

    static let fallbackPaths = [
        "/opt/homebrew/bin/adb",
        "/usr/local/bin/adb",
        "/opt/homebrew/share/android-commandlinetools/platform-tools/adb",
    ]

    public static func locateADB(env: [String: String], fileExists: (String) -> Bool) -> String? {
        if let custom = env["EMBER_ADB"], fileExists(custom) { return custom }
        let pathDirs = (env["PATH"] ?? "").split(separator: ":").map { "\($0)/adb" }
        return (pathDirs + fallbackPaths).first(where: fileExists)
    }

    public func run(_ args: [String], timeout: Double) async throws -> ADBResult {
        guard let adbPath else { throw ADBError.adbNotFound }
        let child = ChildProcess(path: adbPath, args: args)
        return try await withTaskCancellationHandler {
            try await child.run(timeout: timeout)
        } onCancel: {
            child.stop()
        }
    }
}

extension ProcessADBRunner {
    public func openInput(_ args: [String]) throws -> ADBInputPipe {
        guard let adbPath else { throw ADBError.adbNotFound }
        // A write to a pipe whose reader died must fail, not kill the app.
        signal(SIGPIPE, SIG_IGN)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: adbPath)
        process.arguments = args
        let input = Pipe()
        process.standardInput = input
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        return ProcessInputPipe(process: process, handle: input.fileHandleForWriting)
    }

    public func stream(_ args: [String]) -> AsyncThrowingStream<Data, Error> {
        guard let adbPath else {
            return AsyncThrowingStream { $0.finish(throwing: ADBError.adbNotFound) }
        }
        return AsyncThrowingStream { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: adbPath)
            process.arguments = args
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            out.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                if d.isEmpty {
                    h.readabilityHandler = nil
                } else {
                    continuation.yield(d)
                }
            }
            process.terminationHandler = { _ in
                out.fileHandleForReading.readabilityHandler = nil
                let rest = out.fileHandleForReading.readDataToEndOfFile()
                if !rest.isEmpty { continuation.yield(rest) }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                if process.isRunning { process.terminate() }
            }
            do {
                try process.run()
            } catch {
                continuation.finish(throwing: ADBError.failed("Couldn't start adb: \(error.localizedDescription)"))
            }
        }
    }
}

/// One child process, with output drained as it arrives so a large
/// screencap can't fill the pipe and deadlock.
private final class ChildProcess: @unchecked Sendable {
    private let process = Process()
    private let out = Pipe(), err = Pipe()
    private let lock = NSLock()
    private var stdout = Data(), stderr = Data()
    private var continuation: CheckedContinuation<ADBResult, Error>?
    private var finished = false

    init(path: String, args: [String]) {
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice
    }

    func run(timeout: Double) async throws -> ADBResult {
        try await withCheckedThrowingContinuation { cont in
            lock.withLock { continuation = cont }
            out.fileHandleForReading.readabilityHandler = { [weak self] h in
                let d = h.availableData
                self?.lock.withLock { self?.stdout.append(d) }
            }
            err.fileHandleForReading.readabilityHandler = { [weak self] h in
                let d = h.availableData
                self?.lock.withLock { self?.stderr.append(d) }
            }
            process.terminationHandler = { [weak self] p in
                guard let self else { return }
                // Collect anything still buffered after exit.
                self.out.fileHandleForReading.readabilityHandler = nil
                self.err.fileHandleForReading.readabilityHandler = nil
                let restOut = self.out.fileHandleForReading.readDataToEndOfFile()
                let restErr = self.err.fileHandleForReading.readDataToEndOfFile()
                let result: ADBResult = self.lock.withLock {
                    self.stdout.append(restOut)
                    self.stderr.append(restErr)
                    return ADBResult(stdout: self.stdout,
                                     stderr: String(decoding: self.stderr, as: UTF8.self),
                                     exitCode: p.terminationStatus)
                }
                self.finish(.success(result))
            }
            do {
                try process.run()
            } catch {
                finish(.failure(ADBError.failed("Couldn't start adb: \(error.localizedDescription)")))
                return
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                guard let self, self.process.isRunning else { return }
                self.finish(.failure(ADBError.timedOut(seconds: timeout)))
                self.stop()
            }
        }
    }

    func stop() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if self?.process.isRunning == true { kill(pid, SIGKILL) }
        }
    }

    private func finish(_ result: Result<ADBResult, Error>) {
        let cont: CheckedContinuation<ADBResult, Error>? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            defer { continuation = nil }
            return continuation
        }
        cont?.resume(with: result)
    }
}

private final class ProcessInputPipe: ADBInputPipe, @unchecked Sendable {
    private let process: Process
    private let handle: FileHandle
    private let lock = NSLock()

    init(process: Process, handle: FileHandle) {
        self.process = process
        self.handle = handle
    }

    func write(_ d: Data) throws {
        try lock.withLock {
            guard process.isRunning else { throw ADBError.unreachable("key stream closed") }
            try handle.write(contentsOf: d)
        }
    }

    func close() {
        lock.withLock {
            try? handle.close()
            if process.isRunning { process.terminate() }
        }
    }
}
#endif
