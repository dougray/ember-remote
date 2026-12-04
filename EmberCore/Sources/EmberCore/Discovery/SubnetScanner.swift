import Foundation
import Network

public protocol PortProber: Sendable {
    func isOpen(host: String, port: Int, timeout: Double) async -> Bool
}

/// TCP connect probe through Network.framework.
public struct NWPortProber: PortProber {
    public init() {}

    public func isOpen(host: String, port: Int, timeout: Double) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(port)) else { return false }
        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let once = Once()
        return await withCheckedContinuation { cont in
            let finish: @Sendable (Bool) -> Void = { open in
                guard once.claim() else { return }
                conn.cancel()
                cont.resume(returning: open)
            }
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .waiting, .cancelled: finish(false)
                default: break
                }
            }
            conn.start(queue: .global())
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool { lock.withLock { defer { done = true }; return !done } }
}

/// Finds TVs with ADB debugging on by probing port 5555 across the local
/// subnet. Fire OS 7 doesn't advertise adb over mDNS, so this is the only
/// way to find a TV before the receiver app is installed.
public struct SubnetScanner: Sendable {
    let prober: PortProber
    let concurrency: Int
    let timeout: Double

    public init(prober: PortProber = NWPortProber(), concurrency: Int = 32, timeout: Double = 0.4) {
        self.prober = prober
        self.concurrency = concurrency
        self.timeout = timeout
    }

    /// Usable host addresses in an IPv4 range. Only /24 to /30: anything
    /// bigger would take minutes to scan.
    public func hosts(in cidr: String) -> [String] {
        let parts = cidr.split(separator: "/")
        guard parts.count == 2, let prefix = Int(parts[1]), (24...30).contains(prefix),
              let base = Self.ipv4(String(parts[0])) else { return [] }
        let mask: UInt32 = prefix == 0 ? 0 : ~UInt32(0) << (32 - prefix)
        let network = base & mask
        let broadcast = network | ~mask
        return ((network + 1)..<broadcast).map(Self.dotted)
    }

    public func scan(cidr: String, port: Int = DeviceAddress.defaultPort) async -> [String] {
        let all = hosts(in: cidr)
        var found: [String] = []
        await withTaskGroup(of: String?.self) { group in
            var next = 0
            func addNext() {
                guard next < all.count else { return }
                let host = all[next]
                next += 1
                group.addTask { await prober.isOpen(host: host, port: port, timeout: timeout) ? host : nil }
            }
            for _ in 0..<min(concurrency, all.count) { addNext() }
            for await result in group {
                if let result { found.append(result) }
                addNext()
            }
        }
        return found.sorted { (Self.ipv4($0) ?? 0) < (Self.ipv4($1) ?? 0) }
    }

    /// The Mac's own LAN ranges (Wi-Fi and Ethernet). VPN tunnels, including
    /// Tailscale, are skipped. Ranges wider than /24 are narrowed to the
    /// Mac's own /24.
    public static func localIPv4CIDRs() -> [String] {
        var result: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            let name = String(cString: ifa.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge"),
                  let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  let netmask = ifa.ifa_netmask else { continue }
            let ip = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = netmask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let prefix = max(24, mask.nonzeroBitCount)
            let cidr = "\(dotted(ip))/\(min(prefix, 30))"
            if !result.contains(cidr) { result.append(cidr) }
        }
        return result
    }

    static func ipv4(_ s: String) -> UInt32? {
        let octets = s.split(separator: ".", omittingEmptySubsequences: false).compactMap { UInt32($0) }
        guard octets.count == 4, octets.allSatisfy({ $0 <= 255 }) else { return nil }
        return octets.reduce(0) { $0 << 8 | $1 }
    }

    static func dotted(_ v: UInt32) -> String {
        "\(v >> 24 & 255).\(v >> 16 & 255).\(v >> 8 & 255).\(v & 255)"
    }
}
