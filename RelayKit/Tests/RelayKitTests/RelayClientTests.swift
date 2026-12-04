import Foundation
import Testing
@testable import RelayKit

extension StubbedNetwork {
@Suite struct RelayClientTests {
    let creds = RelayCredentials(host: "relay.test:47810", token: "tok", fingerprint: String(repeating: "ab", count: 32))

    func client() -> RelayClient {
        RelayClient(credentials: creds, configuration: StubProtocol.configuration())
    }

    @Test func mapsStatusCodes() async {
        StubProtocol.reset()
        let path = "POST /tvs/t1/command"
        StubProtocol.routes[path] = .init(status: 401)
        await #expect(throws: RelayError.unauthorized) { try await client().send(.up, tv: "t1") }
        StubProtocol.routes[path] = .init(status: 403)
        await #expect(throws: RelayError.forbidden) { try await client().send(.up, tv: "t1") }
        StubProtocol.routes[path] = .init(status: 503, body: "{\"message\":\"Can't reach Living room. Is it on?\"}")
        await #expect(throws: RelayError.tvUnreachable("Can't reach Living room. Is it on?")) {
            try await client().send(.up, tv: "t1")
        }
        StubProtocol.routes = [:]
        StubProtocol.failWith = URLError(.cannotConnectToHost)
        await #expect(throws: RelayError.unreachableRelay) { try await client().send(.up, tv: "t1") }
    }

    @Test func sendEncodesOpenApp() async throws {
        StubProtocol.reset()
        StubProtocol.routes["POST /tvs/t1/command"] = .init(status: 204)
        try await client().send(.openApp, tv: "t1", package: "com.example.app")
        let r = try #require(StubProtocol.requests.last)
        let json = try JSONSerialization.jsonObject(with: r.body) as? [String: String]
        #expect(json == ["command": "open_app", "package": "com.example.app"])
        #expect(r.auth == "Bearer tok")
    }

    @Test func tvsDecodes() async throws {
        StubProtocol.reset()
        StubProtocol.routes["GET /tvs"] = .init(status: 200, body: """
            [{"id":"t1","name":"Living room","accent":"red","reachable":true,
              "apps":[{"label":"Plex","package":"com.plexapp.android"}]}]
            """)
        let tvs = try await client().tvs()
        #expect(tvs == [RelayTV(id: "t1", name: "Living room", accent: "red", reachable: true,
                                apps: [RelayApp(label: "Plex", package: "com.plexapp.android")])])
    }

    @Test func pairChecksMacThenConfirms() async throws {
        StubProtocol.reset()
        let fp = String(repeating: "cd", count: 32)
        let delegate = PinningDelegate(expected: nil)
        delegate.seen = fp   // what TLS would have shown
        // The relay's offer depends on the nonce the client sends, so it's answered from the body.
        let code = "424242"
        StubProtocol.routes["GET /pair/hello"] = .init(status: 204)
        StubProtocol.routes["POST /pair/confirm"] = .init(status: 200, body: """
            {"tvs":[{"id":"t1","name":"Living room","accent":"red","reachable":true,"apps":[]}]}
            """)
        StubProtocol.dynamic["POST /pair"] = { body in
            // The relay only answers a watch that proved the code for the certificate it saw.
            guard field("request", in: body) == PairingCrypto.request(code: code, nonce: nonce(in: body), fingerprint: fp) else {
                return .init(status: 403, body: "{\"message\":\"That code didn't work. Check it and try again.\"}")
            }
            let mac = PairingCrypto.mac(code: code, nonce: nonce(in: body), fingerprint: fp, token: "newtok")
            return .init(status: 200, body: "{\"pairingId\":\"p1\",\"token\":\"newtok\",\"fingerprint\":\"\(fp)\",\"mac\":\"\(mac)\"}")
        }
        let (credentials, tvs) = try await RelayClient.pair(host: "relay.test:47810", code: code,
                                                            configuration: StubProtocol.configuration(), delegate: delegate)
        #expect(credentials == RelayCredentials(host: "relay.test:47810", token: "newtok", fingerprint: fp))
        #expect(tvs.map(\.id) == ["t1"])
        let confirm = try #require(StubProtocol.requests.last)
        let body = try JSONSerialization.jsonObject(with: confirm.body) as? [String: String]
        #expect(body == ["pairingId": "p1", "proof": PairingCrypto.proof(code: code, token: "newtok")])
    }

    @Test func wrongCodeIsBadCodeAndNeverConfirms() async {
        StubProtocol.reset()
        let fp = String(repeating: "cd", count: 32)
        let delegate = PinningDelegate(expected: nil)
        delegate.seen = fp
        StubProtocol.routes["GET /pair/hello"] = .init(status: 204)
        StubProtocol.routes["POST /pair/confirm"] = .init(status: 200, body: "{\"tvs\":[]}")
        // A relay that answers anyway (a fake one) can't make a MAC with the real code.
        StubProtocol.dynamic["POST /pair"] = { body in
            let mac = PairingCrypto.mac(code: "222222", nonce: nonce(in: body), fingerprint: fp, token: "t")
            return .init(status: 200, body: "{\"pairingId\":\"p\",\"token\":\"t\",\"fingerprint\":\"\(fp)\",\"mac\":\"\(mac)\"}")
        }
        await #expect(throws: RelayError.badCode) {
            _ = try await RelayClient.pair(host: "relay.test:47810", code: "111111",
                                           configuration: StubProtocol.configuration(), delegate: delegate)
        }
        #expect(!StubProtocol.requests.contains { $0.path == "/pair/confirm" })
    }

    @Test func swappedCertificateIsRejected() async {
        StubProtocol.reset()
        let realFp = String(repeating: "cd", count: 32)
        let delegate = PinningDelegate(expected: nil)
        delegate.seen = String(repeating: "ee", count: 32)   // someone else's certificate
        StubProtocol.routes["GET /pair/hello"] = .init(status: 204)
        StubProtocol.dynamic["POST /pair"] = { body in
            let mac = PairingCrypto.mac(code: "123456", nonce: nonce(in: body), fingerprint: realFp, token: "t")
            return .init(status: 200, body: "{\"pairingId\":\"p\",\"token\":\"t\",\"fingerprint\":\"\(realFp)\",\"mac\":\"\(mac)\"}")
        }
        await #expect(throws: RelayError.fingerprintMismatch) {
            _ = try await RelayClient.pair(host: "relay.test:47810", code: "123456",
                                           configuration: StubProtocol.configuration(), delegate: delegate)
        }
    }

    @Test func noOpenCodeIsBadCode() async {
        StubProtocol.reset()
        StubProtocol.routes["GET /pair/hello"] = .init(status: 204)
        StubProtocol.routes["POST /pair"] = .init(status: 403, body: "{\"message\":\"That code didn't work. Check it and try again.\"}")
        let delegate = PinningDelegate(expected: nil)
        delegate.seen = String(repeating: "cd", count: 32)
        await #expect(throws: RelayError.badCode) {
            _ = try await RelayClient.pair(host: "relay.test:47810", code: "123456",
                                           configuration: StubProtocol.configuration(), delegate: delegate)
        }
    }
}
}

struct RelayErrorTests {
    @Test func copyIsExact() {
        #expect(RelayError.unreachableRelay.message == "Ember Relay isn't answering.")
        #expect(RelayError.badCode.message == "That code didn't work. Check it and try again.")
        #expect(RelayError.tvUnreachable("Can't reach Living room. Is it on?").message == "Can't reach Living room. Is it on?")
        #expect(RelayError.phoneUnreachable.message == "Can't reach your iPhone.")
        #expect(RelayError.noTV.message == "Open Ember Remote on your iPhone and connect your TV.")
    }
}

/// The nonce a /pair request carried.
func nonce(in body: Data) -> String { field("nonce", in: body) ?? "" }

func field(_ name: String, in body: Data) -> String? {
    ((try? JSONSerialization.jsonObject(with: body)) as? [String: String])?[name]
}
