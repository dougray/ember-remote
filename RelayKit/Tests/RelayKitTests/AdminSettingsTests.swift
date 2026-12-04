import Foundation
import Testing
@testable import RelayKit

@Suite(.serialized)
struct AdminSettingsTests {
    func fresh() -> AdminSettings {
        let suite = "relaykit-tests-\(UUID().uuidString)"
        return AdminSettings(defaults: UserDefaults(suiteName: suite)!,
                             keychainService: "org.embertv.relay.admin.test-\(UUID().uuidString)")
    }

    @Test func adminTokenRoundTripsThroughKeychain() throws {
        let s = fresh()
        #expect(s.adminToken() == nil)
        try s.setAdminToken("secret-admin")
        #expect(s.adminToken() == "secret-admin")
        try s.setAdminToken("changed")
        #expect(s.adminToken() == "changed")
        try s.setAdminToken(nil)
        #expect(s.adminToken() == nil)
    }

    @Test func hostDefaultsToHomeArpa() {
        var s = fresh()
        #expect(s.host == "ember-relay.home.arpa:47810")
        s.host = "192.0.2.5:47810"
        #expect(s.host == "192.0.2.5:47810")
    }

    @Test func isReadyNeedsTokenAndFingerprint() throws {
        var s = fresh()
        #expect(!s.isReady)
        s.fingerprint = String(repeating: "ab", count: 32)
        try s.setAdminToken("t")
        #expect(s.isReady)
        try s.setAdminToken(nil)
    }

    /// Pasting both lines of the relay's setup.txt fills the token and fingerprint.
    @Test func parseSetupReadsBothLines() {
        let fp = String(repeating: "ab", count: 32)
        let parsed = AdminSettings.parseSetup("admin-token=AbC_123-x\nfingerprint=\(fp)\n")
        #expect(parsed?.token == "AbC_123-x")
        #expect(parsed?.fingerprint == fp)
        #expect(AdminSettings.parseSetup("fingerprint=\(fp)") == nil)
        #expect(AdminSettings.parseSetup("admin-token=x\nfingerprint=nothex") == nil)
    }
}
