import Foundation
import Testing
@testable import RelayKit

extension StubbedNetwork {
@Suite struct RelayAdminTests {
    func admin() -> RelayAdmin {
        RelayAdmin(host: "relay.test:47810", adminToken: "adm", fingerprint: String(repeating: "ab", count: 32),
                   configuration: StubProtocol.configuration())
    }

    @Test func openPairingSendsAdminTokenAndDecodesCode() async throws {
        StubProtocol.reset()
        StubProtocol.routes["POST /admin/pairings"] = .init(status: 200, body: "{\"code\":\"012345\",\"expiresAt\":\"2026-12-02T12:10:00Z\"}")
        let (code, expires) = try await admin().openPairing(watchName: "Owner watch", tvIds: ["t1"])
        #expect(code == "012345")
        #expect(expires == ISO8601DateFormatter().date(from: "2026-12-02T12:10:00Z"))
        let r = try #require(StubProtocol.requests.last)
        #expect(r.auth == "Bearer adm")
        let body = try JSONSerialization.jsonObject(with: r.body) as? [String: Any]
        #expect(body?["watchName"] as? String == "Owner watch")
        #expect(body?["tvIds"] as? [String] == ["t1"])
    }

    @Test func listsAndRemovesWatches() async throws {
        StubProtocol.reset()
        StubProtocol.routes["GET /admin/watches"] = .init(status: 200, body: "[{\"id\":\"w1\",\"name\":\"Owner watch\",\"tvIds\":[\"t1\"],\"pairedAt\":1796000000000}]")
        StubProtocol.routes["DELETE /admin/watches/w1"] = .init(status: 204)
        let watches = try await admin().watches()
        #expect(watches.map(\.name) == ["Owner watch"])
        try await admin().removeWatch(id: "w1")
        #expect(StubProtocol.requests.last?.path == "/admin/watches/w1")
    }

    @Test func addTVReturnsId() async throws {
        StubProtocol.reset()
        StubProtocol.routes["POST /admin/tvs"] = .init(status: 200, body: "{\"id\":\"t9\"}")
        #expect(try await admin().addTV(name: "Living room", address: "192.0.2.10", accent: "red") == "t9")
    }

    @Test func wrongAdminTokenIsUnauthorized() async {
        StubProtocol.reset()
        StubProtocol.routes["GET /admin/tvs"] = .init(status: 401)
        await #expect(throws: RelayError.unauthorized) { _ = try await admin().tvs() }
    }
}
}
