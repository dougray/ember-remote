import Testing
@testable import RelayKit

struct WatchModeTests {
    /// The store watch app on a new watch (or after the bundle ID changed): no relay pairing, so through the iPhone.
    @Test func noCredentialsMeansPhoneMode() {
        #expect(WatchMode.resolve(credentials: nil) == .phone)
    }

    @Test func credentialsMeanRelayMode() {
        let c = RelayCredentials(host: "192.0.2.5:47810", token: "t", fingerprint: String(repeating: "ab", count: 32))
        #expect(WatchMode.resolve(credentials: c) == .relay(c))
    }
}
