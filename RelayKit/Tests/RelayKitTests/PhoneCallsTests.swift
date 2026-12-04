import Foundation
import Testing
@testable import RelayKit

/// Stands in for WatchConnectivity: answers from a closure, or throws, or is slow.
struct FakeTransport: BridgeTransport {
    var answer: @Sendable ([String: Any]) async throws -> [String: Any]

    func send(_ message: [String: Any], timeout: Double) async throws -> [String: Any] {
        nonisolated(unsafe) let m = message
        return try await withThrowingTaskGroup(of: SendableDict.self) { group in
            group.addTask { SendableDict(try await answer(m)) }
            group.addTask {
                try await Task.sleep(for: .seconds(timeout))
                throw RelayError.phoneUnreachable
            }
            let first = try await group.next()!
            group.cancelAll()
            return first.value
        }
    }
}

struct SendableDict: @unchecked Sendable {
    let value: [String: Any]
    init(_ v: [String: Any]) { value = v }
}

@MainActor
struct PhoneCallsTests {
    static let living = RelayTV(id: "t1", name: "Living room", accent: "red", reachable: true, apps: [])

    @Test func tvsDecodesReply() async throws {
        let data = try JSONEncoder().encode([Self.living])
        let calls = PhoneCalls(transport: FakeTransport { _ in ["tvs": data] })
        #expect(try await calls.tvs() == [Self.living])
    }

    @Test func sendMapsErrorReply() async {
        let calls = PhoneCalls(transport: FakeTransport { _ in
            ["error": "tvUnreachable", "message": "Can't reach Living room. Is it on?"]
        })
        await #expect(throws: RelayError.tvUnreachable("Can't reach Living room. Is it on?")) {
            try await calls.send(.up, tv: "t1", package: nil)
        }
    }

    @Test func unreachablePhoneShowsPlainLine() async throws {
        let data = try JSONEncoder().encode([Self.living])
        let calls = PhoneCalls(transport: FakeTransport { m in
            if m["op"] as? String == "tvs" { return ["tvs": data] }
            throw RelayError.phoneUnreachable
        })
        let model = WatchModel(calls: calls, defaults: UserDefaults(suiteName: "phonecalls-\(UUID().uuidString)")!)
        await model.refresh()
        await model.press(.playPause)
        #expect(model.errorLine == "Can't reach your iPhone.")
    }

    @Test func slowPhoneTimesOut() async {
        let calls = PhoneCalls(transport: FakeTransport { _ in
            try await Task.sleep(for: .seconds(10))
            return [:]
        }, timeout: 0.5)
        let start = ContinuousClock.now
        await #expect(throws: RelayError.phoneUnreachable) { try await calls.send(.up, tv: "t1", package: nil) }
        #expect(ContinuousClock.now - start < .seconds(1))
    }
}
