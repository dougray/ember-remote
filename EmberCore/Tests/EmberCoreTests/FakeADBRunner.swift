import Foundation
@testable import EmberCore

/// Scripted ADB runner for tests. Responses are keyed by the space-joined
/// arguments; a queue per key lets one command answer differently each call.
final class FakeADBRunner: ADBRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var queues: [String: [Result<ADBResult, ADBError>]] = [:]
    private var fallback: [String: Result<ADBResult, ADBError>] = [:]
    private(set) var calls: [[String]] = []

    /// Every call to `args` returns this (after any queued responses run out).
    func always(_ args: [String], _ stdout: String = "", exitCode: Int32 = 0) {
        lock.withLock { fallback[args.joined(separator: " ")] = .success(.init(stdout: Data(stdout.utf8), stderr: "", exitCode: exitCode)) }
    }

    func always(_ args: [String], data: Data) {
        lock.withLock { fallback[args.joined(separator: " ")] = .success(.init(stdout: data, stderr: "", exitCode: 0)) }
    }

    func alwaysFail(_ args: [String], _ error: ADBError) {
        lock.withLock { fallback[args.joined(separator: " ")] = .failure(error) }
    }

    /// Successive calls to `args` return these, in order.
    func queue(_ args: [String], _ outputs: [String]) {
        lock.withLock {
            queues[args.joined(separator: " "), default: []] += outputs.map {
                .success(.init(stdout: Data($0.utf8), stderr: "", exitCode: 0))
            }
        }
    }

    func queueResults(_ args: [String], _ results: [Result<ADBResult, ADBError>]) {
        lock.withLock { queues[args.joined(separator: " "), default: []] += results }
    }

    func calls(matching prefix: [String]) -> [[String]] {
        lock.withLock { calls.filter { Array($0.prefix(prefix.count)) == prefix } }
    }

    func run(_ args: [String], timeout: Double) async throws -> ADBResult {
        let key = args.joined(separator: " ")
        let result: Result<ADBResult, ADBError>? = lock.withLock {
            calls.append(args)
            if var q = queues[key], !q.isEmpty {
                let first = q.removeFirst()
                queues[key] = q
                return first
            }
            return fallback[key]
        }
        guard let result else { throw ADBError.failed("FakeADBRunner: no response for \(key)") }
        return try result.get()
    }
}
