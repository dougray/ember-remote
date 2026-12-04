import Foundation

/// Where a TV's ADB server listens: an IP or hostname plus a port.
public struct DeviceAddress: Hashable, Codable, Sendable {
    public static let defaultPort = 5555

    public let host: String
    public let port: Int

    public init(host: String, port: Int = DeviceAddress.defaultPort) {
        self.host = host
        self.port = port
    }

    /// Accepts "host", "host:port" and "[ipv6]:port".
    public init?(parsing raw: String) {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var host = s
        var portText: Substring?
        if s.hasPrefix("[") {
            guard let close = s.firstIndex(of: "]") else { return nil }
            host = String(s[s.index(after: s.startIndex)..<close])
            let rest = s[s.index(after: close)...]
            if !rest.isEmpty {
                guard rest.hasPrefix(":") else { return nil }
                portText = rest.dropFirst()
            }
        } else if let colon = s.lastIndex(of: ":"), s.filter({ $0 == ":" }).count == 1 {
            host = String(s[..<colon])
            portText = s[s.index(after: colon)...]
        }
        guard !host.isEmpty, !host.contains(where: \.isWhitespace) else { return nil }
        var port = Self.defaultPort
        if let portText {
            guard let p = Int(portText), (1...65535).contains(p) else { return nil }
            port = p
        }
        self.init(host: host, port: port)
    }

    /// The serial adb uses for a network device.
    public var serial: String {
        host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }
}
