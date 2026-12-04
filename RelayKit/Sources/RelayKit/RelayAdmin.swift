import Foundation

/// The Mac's side: adding TVs, opening pairing codes and removing watches, with the admin token.
public actor RelayAdmin {
    private let transport: Transport

    public init(host: String, adminToken: String, fingerprint: String,
                configuration: URLSessionConfiguration = .ephemeral) {
        transport = Transport(host: host, bearer: adminToken, configuration: configuration,
                              delegate: PinningDelegate(expected: fingerprint))
    }

    public func tvs() async throws -> [RelayAdminTV] {
        try decode([RelayAdminTV].self, try await transport.call("GET", "/admin/tvs"))
    }

    /// Adds a TV; the relay then waits up to a minute for "Allow USB debugging" on it.
    public func addTV(name: String, address: String, accent: String) async throws -> String {
        struct Added: Decodable { let id: String }
        let data = try await transport.call("POST", "/admin/tvs", body: ["name": name, "address": address, "accent": accent])
        return try decode(Added.self, data).id
    }

    public func removeTV(id: String) async throws {
        _ = try await transport.call("DELETE", "/admin/tvs/\(RelayClient.escape(id))")
    }

    public func openPairing(watchName: String, tvIds: [String]) async throws -> (code: String, expiresAt: Date) {
        struct Opened: Decodable { let code: String; let expiresAt: String }
        let data = try await transport.call("POST", "/admin/pairings", body: ["watchName": watchName, "tvIds": tvIds])
        let o = try decode(Opened.self, data)
        guard let date = Self.parseDate(o.expiresAt) else { throw RelayError.unreachableRelay }
        return (o.code, date)
    }

    public func watches() async throws -> [RelayWatch] {
        try decode([RelayWatch].self, try await transport.call("GET", "/admin/watches"))
    }

    public func removeWatch(id: String) async throws {
        _ = try await transport.call("DELETE", "/admin/watches/\(RelayClient.escape(id))")
    }

    /// The relay sends Java's Instant.toString(), with or without fractional seconds.
    static func parseDate(_ s: String) -> Date? {
        let plain = ISO8601DateFormatter()
        if let d = plain.date(from: s) { return d }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: s)
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw RelayError.unreachableRelay
        }
    }
}
