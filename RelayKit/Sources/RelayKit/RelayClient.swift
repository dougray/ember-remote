import Foundation

/// The calls a watch makes once paired. A protocol so the watch's model can be tested with a fake.
public protocol RelayCalls: Sendable {
    func tvs() async throws -> [RelayTV]
    func send(_ command: RelayCommand, tv: String, package: String?) async throws
    /// An app's tile picture, when this path has one (the iPhone does; a relay doesn't).
    func art(package: String) async -> Data?
}

public extension RelayCalls {
    func art(package: String) async -> Data? { nil }
}

/// A paired watch talking to Ember Relay, trusting only the relay's own certificate.
public actor RelayClient: RelayCalls {
    private let transport: Transport

    public init(credentials: RelayCredentials, configuration: URLSessionConfiguration = .ephemeral) {
        transport = Transport(host: credentials.host, bearer: credentials.token, configuration: configuration,
                              delegate: PinningDelegate(expected: credentials.fingerprint))
    }

    public func tvs() async throws -> [RelayTV] {
        let data = try await transport.call("GET", "/tvs")
        do {
            return try JSONDecoder().decode([RelayTV].self, from: data)
        } catch {
            throw RelayError.unreachableRelay
        }
    }

    public func send(_ command: RelayCommand, tv: String, package: String? = nil) async throws {
        var body: [String: Any] = ["command": command.rawValue]
        if let package { body["package"] = package }
        _ = try await transport.call("POST", "/tvs/\(Self.escape(tv))/command", body: body)
    }

    private struct Offer: Decodable {
        let pairingId: String
        let token: String
        let fingerprint: String
        let mac: String
    }

    private struct Confirmed: Decodable {
        let tvs: [RelayTV]
    }

    /// Pairs with the 6-digit code shown on the Mac. The code never leaves the watch.
    /// 1. A first request shows the relay's certificate.
    /// 2. The watch proves it knows the code, bound to that certificate; wrong guesses count on the relay.
    /// 3. The relay answers with a token and an HMAC the watch checks, then the watch confirms.
    public static func pair(host: String, code: String,
                            configuration: URLSessionConfiguration = .ephemeral,
                            delegate: PinningDelegate = PinningDelegate(expected: nil)) async throws -> (RelayCredentials, [RelayTV]) {
        let open = Transport(host: host, bearer: nil, configuration: configuration, delegate: delegate)
        _ = try await open.call("GET", "/pair/hello")
        guard let seen = delegate.seen else { throw RelayError.unreachableRelay }

        // From here on, only that certificate is trusted.
        let pinnedDelegate = PinningDelegate(expected: seen)
        pinnedDelegate.seen = seen
        let pinned = Transport(host: host, bearer: nil, configuration: configuration, delegate: pinnedDelegate)
        let nonce = PairingCrypto.newNonce()
        let data = try await pinned.call("POST", "/pair",
                                         body: ["nonce": nonce, "request": PairingCrypto.request(code: code, nonce: nonce, fingerprint: seen)],
                                         statusErrors: [403: .badCode, 404: .badCode, 410: .badCode])
        guard let offer = try? JSONDecoder().decode(Offer.self, from: data) else { throw RelayError.unreachableRelay }
        guard PairingCrypto.mac(code: code, nonce: nonce, fingerprint: offer.fingerprint, token: offer.token) == offer.mac else {
            throw RelayError.badCode
        }
        guard offer.fingerprint == seen else { throw RelayError.fingerprintMismatch }
        let confirmed = try await pinned.call("POST", "/pair/confirm",
                                              body: ["pairingId": offer.pairingId, "proof": PairingCrypto.proof(code: code, token: offer.token)],
                                              statusErrors: [403: .badCode, 410: .badCode])
        let tvs = (try? JSONDecoder().decode(Confirmed.self, from: confirmed).tvs) ?? []
        return (RelayCredentials(host: host, token: offer.token, fingerprint: offer.fingerprint), tvs)
    }

    static func escape(_ id: String) -> String {
        id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }
}
