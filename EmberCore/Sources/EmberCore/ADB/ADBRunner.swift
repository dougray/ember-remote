import Foundation

public struct ADBResult: Sendable {
    public let stdout: Data
    public let stderr: String
    public let exitCode: Int32

    public init(stdout: Data, stderr: String, exitCode: Int32) {
        self.stdout = stdout
        self.stderr = stderr
        self.exitCode = exitCode
    }

    /// stdout as UTF-8 text.
    public var text: String { String(decoding: stdout, as: UTF8.self) }
}

public enum ADBError: Error, Equatable, Sendable {
    case adbNotFound
    case timedOut(seconds: Double)
    case unreachable(String)
    case unauthorized
    case failed(String)

    /// Copy shown to the user.
    public var userMessage: String {
        switch self {
        case .adbNotFound:
            "adb not found. Install it with: brew install android-platform-tools"
        case .timedOut, .unreachable:
            "TV not reachable. Check it's on and on the same network."
        case .unauthorized:
            "Look at your TV and choose Allow."
        case .failed(let detail):
            detail
        }
    }
}

/// Runs one `adb` invocation. Real runs go through `ProcessADBRunner`;
/// tests use a scripted fake.
public protocol ADBRunner: Sendable {
    func run(_ args: [String], timeout: Double) async throws -> ADBResult
    /// stdout of a long-running command, as it arrives.
    func stream(_ args: [String]) -> AsyncThrowingStream<Data, Error>
    /// A long-running command whose stdin stays open for writing.
    func openInput(_ args: [String]) throws -> ADBInputPipe
}

public protocol ADBInputPipe: Sendable {
    func write(_ d: Data) throws
    func close()
}

extension ADBRunner {
    public func openInput(_ args: [String]) throws -> ADBInputPipe {
        throw ADBError.failed("input pipes unsupported")
    }

    public func stream(_ args: [String]) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { $0.finish(throwing: ADBError.failed("streaming unsupported")) }
    }
}
