import Foundation
import Network

public struct DiscoveredReceiver: Hashable, Sendable {
    public let name: String
    public let host: String
    public let port: Int

    public init(name: String, host: String, port: Int) {
        self.name = name
        self.host = host
        self.port = port
    }
}

/// Finds Ember Receivers advertising `_ember._tcp` on the local network and
/// resolves each to an IPv4 address and port.
public final class ReceiverBrowser: @unchecked Sendable {
    public static let serviceType = "_ember._tcp"

    private let onChange: @Sendable ([DiscoveredReceiver]) -> Void
    private let q = DispatchQueue(label: "org.embertv.browser")
    private var browser: NWBrowser?
    private var resolved: [String: DiscoveredReceiver] = [:]
    private var resolvers: [String: NWConnection] = [:]

    public init(onChange: @escaping @Sendable ([DiscoveredReceiver]) -> Void) {
        self.onChange = onChange
    }

    public func start() {
        let b = NWBrowser(for: .bonjour(type: Self.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in self?.update(results) }
        b.start(queue: q)
        browser = b
    }

    public func stop() {
        browser?.cancel()
        browser = nil
        resolvers.values.forEach { $0.cancel() }
        resolvers = [:]
    }

    private func update(_ results: Set<NWBrowser.Result>) {
        var names: Set<String> = []
        for r in results {
            guard case .service(let name, _, _, _) = r.endpoint else { continue }
            names.insert(name)
            if resolved[name] == nil, resolvers[name] == nil { resolve(name, r.endpoint) }
        }
        let gone = resolved.keys.filter { !names.contains($0) }
        gone.forEach { resolved.removeValue(forKey: $0) }
        if !gone.isEmpty { publish() }
    }

    private func resolve(_ name: String, _ endpoint: NWEndpoint) {
        let params = NWParameters.tcp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        let c = NWConnection(to: endpoint, using: params)
        resolvers[name] = c
        c.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                if case .hostPort(let host, let port)? = c.currentPath?.remoteEndpoint {
                    let h = Self.describe(host)
                    self.resolved[name] = DiscoveredReceiver(name: name, host: h, port: Int(port.rawValue))
                    self.publish()
                }
                c.cancel()
                self.resolvers.removeValue(forKey: name)
            case .failed, .cancelled:
                self.resolvers.removeValue(forKey: name)
            default:
                break
            }
        }
        c.start(queue: q)
    }

    private func publish() {
        onChange(resolved.values.sorted { $0.name < $1.name })
    }

    static func describe(_ host: NWEndpoint.Host) -> String {
        switch host {
        case .ipv4(let a): return "\(a)".split(separator: "%").first.map(String.init) ?? "\(a)"
        case .ipv6(let a): return "\(a)"
        case .name(let n, _): return n
        @unknown default: return "\(host)"
        }
    }
}

/// Second screen is for the TV in the room: only addresses on the Mac's own
/// LAN count. Tailscale and other routed links don't.
public enum LocalNetwork {
    /// `host` as an IPv4 address on the Mac's LAN, or nil. A hostname is
    /// resolved first, and its LAN address chosen if it has one (a TV saved
    /// by name can resolve to both a LAN and a Tailscale address).
    public static func localAddress(_ host: String, localCIDRs: [String],
                                    resolve: @Sendable (String) async -> [String] = resolveIPv4) async -> String? {
        if SubnetScanner.ipv4(host) != nil { return isLocal(host, localCIDRs: localCIDRs) ? host : nil }
        return await resolve(host).first { isLocal($0, localCIDRs: localCIDRs) }
    }

    public static func resolveIPv4(_ host: String) async -> [String] {
        await Task.detached {
            var hints = addrinfo(ai_flags: 0, ai_family: AF_INET, ai_socktype: SOCK_STREAM, ai_protocol: 0,
                                 ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
            var res: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &res) == 0, let first = res else { return [String]() }
            defer { freeaddrinfo(res) }
            var out: [String] = []
            for p in sequence(first: first, next: { $0.pointee.ai_next }) {
                guard let sa = p.pointee.ai_addr else { continue }
                let v = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                let ip = SubnetScanner.dotted(v)
                if !out.contains(ip) { out.append(ip) }
            }
            return out
        }.value
    }

    public static func isLocal(_ host: String, localCIDRs: [String]) -> Bool {
        guard let ip = SubnetScanner.ipv4(host) else { return false }
        if ip >> 24 == 127 || ip >> 16 == 0xA9FE { return true }  // loopback, link-local
        for cidr in localCIDRs {
            let parts = cidr.split(separator: "/")
            guard parts.count == 2, let base = SubnetScanner.ipv4(String(parts[0])),
                  let prefix = Int(parts[1]), (0...32).contains(prefix) else { continue }
            let mask: UInt32 = prefix == 0 ? 0 : ~UInt32(0) << (32 - prefix)
            if ip & mask == base & mask { return true }
        }
        return false
    }
}
