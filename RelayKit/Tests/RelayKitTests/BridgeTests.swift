import Foundation
import Testing
@testable import RelayKit

/// Records what the phone was asked to do; sends can be made slow.
actor FakePhone {
    var sent: [(RelayCommand, String, String?)] = []
    var delayFirstMs = 0

    func record(_ c: RelayCommand, _ tv: String, _ pkg: String?) async {
        if delayFirstMs > 0 {
            let d = delayFirstMs
            delayFirstMs = 0
            try? await Task.sleep(for: .milliseconds(d))
        }
        sent.append((c, tv, pkg))
    }

    func setDelay(_ ms: Int) { delayFirstMs = ms }
}

struct BridgeTests {
    static let living = RelayTV(id: "t1", name: "Living room", accent: "red", reachable: true,
                                apps: [RelayApp(label: "Plex", package: "com.plexapp.android")])

    func server(_ phone: FakePhone, tvs: [RelayTV] = [living], waitMs: Int = 2000) -> BridgeServer {
        BridgeServer(tvs: { tvs }, send: { c, tv, pkg in await phone.record(c, tv, pkg) }, waitMs: waitMs)
    }

    @Test func roundTripsTVs() async throws {
        let reply = await server(FakePhone()).handle(BridgeMessage.tvsRequest())
        #expect(try BridgeMessage.decodeTVs(reply) == [Self.living])
    }

    @Test func noTVGivesEmptyList() async throws {
        let reply = await server(FakePhone(), tvs: []).handle(BridgeMessage.tvsRequest())
        #expect(try BridgeMessage.decodeTVs(reply) == [])
    }

    @Test func sendRunsCommand() async {
        let phone = FakePhone()
        let reply = await server(phone).handle(BridgeMessage.sendRequest(.volumeUp, tv: "t1", package: nil))
        #expect(BridgeMessage.decodeError(reply) == nil)
        let sent = await phone.sent
        #expect(sent.count == 1)
        #expect(sent.first?.0 == .volumeUp && sent.first?.1 == "t1" && sent.first?.2 == nil)
    }

    @Test func openAppOnlyListedPackages() async {
        let phone = FakePhone()
        let reply = await server(phone).handle(BridgeMessage.sendRequest(.openApp, tv: "t1", package: "com.example.other"))
        #expect(BridgeMessage.decodeError(reply) == .forbidden)
        #expect(await phone.sent.isEmpty)
    }

    /// A press still waiting when its time is up is dropped, never sent late.
    @Test func expiredSendIsDropped() async {
        let phone = FakePhone()
        await phone.setDelay(400)
        let s = server(phone, waitMs: 100)
        async let first = s.handle(BridgeMessage.sendRequest(.up, tv: "t1", package: nil))
        try? await Task.sleep(for: .milliseconds(30))
        let second = await s.handle(BridgeMessage.sendRequest(.down, tv: "t1", package: nil))
        _ = await first
        #expect(BridgeMessage.decodeError(second) == .tvUnreachable("Can't reach Living room. Is it on?"))
        try? await Task.sleep(for: .milliseconds(500))
        #expect(await phone.sent.map(\.0) == [.up])
    }

    /// A send that runs on and on (a TV slow to answer, a long app launch) still gets a reply in time.
    @Test func hungSendRepliesUnreachableInTime() async {
        let s = BridgeServer(tvs: { [Self.living] }, send: { _, _, _ in
            await withCheckedContinuation { (_: CheckedContinuation<Void, Never>) in }   // never returns
        }, waitMs: 2000, runMs: 300)
        let start = ContinuousClock.now
        let reply = await s.handle(BridgeMessage.sendRequest(.up, tv: "t1", package: nil))
        #expect(BridgeMessage.decodeError(reply) == .tvUnreachable("Can't reach Living room. Is it on?"))
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    /// App artwork for the watch's tiles, small enough for one WatchConnectivity message.
    @Test func artRoundTrips() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let s = BridgeServer(tvs: { [Self.living] }, send: { _, _, _ in }, art: { pkg in pkg == "com.plexapp.android" ? png : nil })
        #expect(BridgeMessage.decodeArt(await s.handle(BridgeMessage.artRequest("com.plexapp.android"))) == png)
        #expect(BridgeMessage.decodeArt(await s.handle(BridgeMessage.artRequest("com.example.none"))) == nil)
    }

    @Test func unknownOpIsError() async {
        let reply = await server(FakePhone()).handle(["op": "reboot"])
        #expect(BridgeMessage.decodeError(reply) != nil)
    }
}
