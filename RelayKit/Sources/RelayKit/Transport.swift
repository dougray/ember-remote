import Foundation

/// JSON over HTTPS to the relay, with its errors mapped to RelayError.
struct Transport: Sendable {
    let host: String
    let session: URLSession
    let bearer: String?

    init(host: String, bearer: String?, configuration: URLSessionConfiguration, delegate: PinningDelegate) {
        self.host = host
        self.bearer = bearer
        configuration.timeoutIntervalForRequest = 6
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    /// Sends a request; returns the body of a 2xx answer.
    func call(_ method: String, _ path: String, body: [String: Any]? = nil,
              statusErrors: [Int: RelayError] = [:]) async throws -> Data {
        guard let url = URL(string: "https://\(host)\(path)") else { throw RelayError.unreachableRelay }
        var request = URLRequest(url: url)
        request.httpMethod = method
        if let bearer { request.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw RelayError.unreachableRelay
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return data }
        if let mapped = statusErrors[status] { throw mapped }
        switch status {
        case 401: throw RelayError.unauthorized
        case 403: throw RelayError.forbidden
        case 503: throw RelayError.tvUnreachable(Self.message(in: data) ?? RelayError.unreachableRelay.message)
        default: throw RelayError.unreachableRelay
        }
    }

    static func message(in data: Data) -> String? {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["message"] as? String
    }
}
