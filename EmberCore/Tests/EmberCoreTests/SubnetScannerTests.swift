import Foundation
import Testing
@testable import EmberCore

struct FakeProber: PortProber {
    var open: Set<String> = []
    var delay: Double = 0
    func isOpen(host: String, port: Int, timeout: Double) async -> Bool {
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
        return open.contains(host)
    }
}

@Suite struct SubnetScannerTests {
    @Test func hostsInSlash24() {
        let hosts = SubnetScanner(prober: FakeProber()).hosts(in: "192.0.2.0/24")
        #expect(hosts.count == 254)
        #expect(hosts.first == "192.0.2.1")
        #expect(hosts.last == "192.0.2.254")
    }

    @Test func slash30HasTwoHosts() {
        #expect(SubnetScanner(prober: FakeProber()).hosts(in: "192.0.2.76/30") == ["192.0.2.77", "192.0.2.78"])
    }

    @Test(arguments: ["198.51.0.0/16", "192.0.2.0/31", "nonsense", "192.0.2.300/24"])
    func refusesBadOrHugeRanges(_ cidr: String) {
        #expect(SubnetScanner(prober: FakeProber()).hosts(in: cidr).isEmpty)
    }

    @Test func scanFindsOpenHostsSortedNumerically() async {
        let scanner = SubnetScanner(prober: FakeProber(open: ["192.0.2.42", "192.0.2.10"]))
        #expect(await scanner.scan(cidr: "192.0.2.0/24") == ["192.0.2.10", "192.0.2.42"])
    }

    @Test func scanRunsConcurrently() async {
        let scanner = SubnetScanner(prober: FakeProber(delay: 0.05), concurrency: 32, timeout: 0.05)
        let start = Date()
        _ = await scanner.scan(cidr: "192.0.2.0/24")
        #expect(Date().timeIntervalSince(start) < 6)   // one at a time would take 12.7 s
    }
}
