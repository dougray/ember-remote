import Foundation
import Network
import Testing
@testable import EmberCore

final class ReceiverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: [DiscoveredReceiver] = []
    func set(_ r: [DiscoveredReceiver]) { lock.withLock { latest = r } }
    var all: [DiscoveredReceiver] { lock.withLock { latest } }
}

@Suite struct LocalNetworkTests {
    @Test func insideLocalRange() {
        #expect(LocalNetwork.isLocal("192.0.2.40", localCIDRs: ["192.0.2.0/24"]))
    }

    @Test func tailscaleAddressIsNotLocal() {
        #expect(!LocalNetwork.isLocal("100.64.0.1", localCIDRs: ["192.0.2.0/24"]))
    }

    @Test func otherSubnetIsNotLocal() {
        #expect(!LocalNetwork.isLocal("198.51.100.7", localCIDRs: ["192.0.2.0/24", "192.0.2.128/25"]))
    }

    @Test func linkLocalAndLoopbackCountAsLocal() {
        #expect(LocalNetwork.isLocal("169.254.10.20", localCIDRs: []))
        #expect(LocalNetwork.isLocal("127.0.0.1", localCIDRs: []))
    }

    @Test func hostnameResolvedToLocalAddress() async {
        let addr = await LocalNetwork.localAddress("tv.example", localCIDRs: ["192.0.2.0/24"],
                                                   resolve: { _ in ["100.64.0.1", "192.0.2.40"] })
        #expect(addr == "192.0.2.40")
    }

    @Test func hostnameWithOnlyRemoteAddressesIsRefused() async {
        let addr = await LocalNetwork.localAddress("tv.example", localCIDRs: ["192.0.2.0/24"],
                                                   resolve: { _ in ["100.64.0.1"] })
        #expect(addr == nil)
    }

    @Test func ipPassesThroughWithoutResolving() async {
        let addr = await LocalNetwork.localAddress("192.0.2.9", localCIDRs: ["192.0.2.0/24"],
                                                   resolve: { _ in Issue.record("resolved an IP"); return [] })
        #expect(addr == "192.0.2.9")
    }

    @Test func unparseableIsNotLocal() {
        #expect(!LocalNetwork.isLocal("not-an-ip", localCIDRs: ["192.0.2.0/24"]))
    }
}

@Suite
struct ReceiverBrowserTests {
    @Test func findsAdvertisedReceiver() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.service = NWListener.Service(name: "tv.example-test", type: "_ember._tcp")
        listener.newConnectionHandler = { $0.cancel() }
        listener.start(queue: .global())
        defer { listener.cancel() }
        let box = ReceiverBox()
        let browser = ReceiverBrowser { box.set($0) }
        browser.start()
        defer { browser.stop() }
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, !box.all.contains(where: { $0.name == "tv.example-test" }) {
            try await Task.sleep(for: .milliseconds(100))
        }
        let found = box.all.first { $0.name == "tv.example-test" }
        #expect(found != nil)
        #expect(found?.port == Int(listener.port?.rawValue ?? 0))
    }
}
