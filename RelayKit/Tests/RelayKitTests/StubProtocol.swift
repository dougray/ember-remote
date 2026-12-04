import Foundation
import Testing

/// Answers URLSession requests from a table, so the client can be tested without a relay.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    struct Response: Sendable {
        var status: Int
        var body: String = ""
    }

    nonisolated(unsafe) static var routes: [String: Response] = [:]   // "POST /pair" -> response
    /** Routes whose answer depends on the request body. */
    nonisolated(unsafe) static var dynamic: [String: @Sendable (Data) -> Response] = [:]
    nonisolated(unsafe) static var requests: [(path: String, body: Data, auth: String?)] = []
    nonisolated(unsafe) static var failWith: URLError?
    static let lock = NSLock()

    static func reset() {
        lock.withLock {
            routes = [:]
            dynamic = [:]
            requests = []
            failWith = nil
        }
    }

    static func configuration() -> URLSessionConfiguration {
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [StubProtocol.self]
        return c
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? ""
        let body = request.httpBody ?? request.httpBodyStream.map(Self.read) ?? Data()
        let (route, failure): (Response?, URLError?) = Self.lock.withLock {
            Self.requests.append((path, body, request.value(forHTTPHeaderField: "Authorization")))
            let key = "\(method) \(path)"
            return (Self.dynamic[key].map { $0(body) } ?? Self.routes[key], Self.failWith)
        }
        if let failure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let r = route ?? Response(status: 404, body: "{\"message\":\"Not found.\"}")
        let http = HTTPURLResponse(url: request.url!, statusCode: r.status, httpVersion: "HTTP/1.1",
                                   headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(r.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            data.append(buffer, count: n)
        }
        return data
    }
}

/// Every suite that uses StubProtocol nests in here, so they run one at a time.
@Suite(.serialized) enum StubbedNetwork {}
