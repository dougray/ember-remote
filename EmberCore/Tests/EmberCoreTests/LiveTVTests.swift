import Foundation
import Testing
@testable import EmberCore

/// Read-only checks against a real TV. Off unless EMBER_TV is set, e.g.
/// `EMBER_TV=192.0.2.10:5555 swift test --filter LiveTV`. Never sends keys.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["EMBER_TV"] != nil))
struct LiveTVTests {
    let address = DeviceAddress(parsing: ProcessInfo.processInfo.environment["EMBER_TV"] ?? "")!
    let client = ADBClient(runner: ProcessADBRunner(), commandTimeout: 15)

    @Test func loadsRealAppArt() async throws {
        #expect(await client.connect(address) == .connected)
        let apps = try await AppCatalog(client: client, address: address).installedApps()
        let loader = AppArtLoader(client: client, address: address)
        var named = 0, pictured = 0
        for app in apps {
            let start = Date()
            let art = try? await loader.load(app.id)
            print("art \(app.id): label=\(art?.label ?? "-") image=\(art?.image?.count ?? 0)B banner=\(art?.isBanner ?? false) \(String(format: "%.1f", Date().timeIntervalSince(start)))s")
            if art?.label != nil { named += 1 }
            if art?.image != nil { pictured += 1 }
        }
        #expect(named > apps.count / 2)
        #expect(pictured > apps.count / 2)
    }
}
