import Foundation
import Testing
@testable import RelayKit

/// The iPhone pairs the relay (a real keyboard) and hands the result to the watch.
struct WatchSetupTests {
    let creds = RelayCredentials(host: "192.0.2.5:47810", token: "tok", fingerprint: String(repeating: "ab", count: 32))

    @Test func credentialsRoundTrip() {
        #expect(WatchSetup.decode(WatchSetup.useRelay(creds)) == .useRelay(creds))
    }

    @Test func stopUsingRelayRoundTrips() {
        #expect(WatchSetup.decode(WatchSetup.stopUsingRelay()) == .stopUsingRelay)
    }

    @Test func unrelatedMessageIsIgnored() {
        #expect(WatchSetup.decode(["op": "tvs"]) == nil)
        #expect(WatchSetup.decode(["relay": Data("not json".utf8)]) == nil)
    }

    /// Typed on a phone: a bare address gets the relay's port.
    @Test func hostGetsDefaultPort() {
        #expect(WatchSetup.normalizedHost(" 192.0.2.5 ") == "192.0.2.5:47810")
        #expect(WatchSetup.normalizedHost("192.0.2.5:1234") == "192.0.2.5:1234")
    }
}
