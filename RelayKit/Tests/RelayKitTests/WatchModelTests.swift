import Foundation
import Testing
@testable import RelayKit

/// A relay that records commands; sends can be held open to test what piles up meanwhile.
actor FakeCalls: RelayCalls {
    var list: [RelayTV]
    var sent: [RelayCommand] = []
    var failure: RelayError?
    var tvsFailure: RelayError?
    private var gate: CheckedContinuation<Void, Never>?
    var holdNext = false

    init(_ list: [RelayTV]) { self.list = list }

    func tvs() async throws -> [RelayTV] {
        if let tvsFailure { throw tvsFailure }
        return list
    }

    func send(_ command: RelayCommand, tv: String, package: String?) async throws {
        sent.append(command)
        if holdNext {
            holdNext = false
            await withCheckedContinuation { gate = $0 }
        }
        if let failure { throw failure }
    }

    func setFailure(_ e: RelayError?) { failure = e }
    func art(package: String) async -> Data? { package == "com.plexapp.android" ? Data([1, 2, 3]) : nil }
    func setTvsFailure(_ e: RelayError?) { tvsFailure = e }
    func hold() { holdNext = true }
    func release() { gate?.resume(); gate = nil }
    var isHolding: Bool { gate != nil }
}

@MainActor
struct WatchModelTests {
    static let living = RelayTV(id: "t1", name: "Living room", accent: "red", reachable: true,
                                apps: [RelayApp(label: "Plex", package: "com.plexapp.android")])
    static let bedroom = RelayTV(id: "t2", name: "Bedroom", accent: "red", reachable: true, apps: [])

    func defaults() -> UserDefaults { UserDefaults(suiteName: "watchmodel-\(UUID().uuidString)")! }

    @Test func crownSendsOneVolumeStepPerDetent() async {
        let calls = FakeCalls([Self.living])
        let m = WatchModel(calls: calls, defaults: defaults())
        await m.refresh()
        m.crown(delta: 0.4)
        m.crown(delta: 0.7)
        m.crown(delta: 1.2)
        await m.waitForVolume()
        #expect(await calls.sent == [.volumeUp, .volumeUp])
        m.crown(delta: -1.0)
        await m.waitForVolume()
        #expect(await calls.sent.last == .volumeDown)
    }

    @Test func fastCrownQueuesAtMostFive() async throws {
        let calls = FakeCalls([Self.living])
        let m = WatchModel(calls: calls, defaults: defaults())
        await m.refresh()
        await calls.hold()
        m.crown(delta: 1)                       // first step goes out and is held
        while await !calls.isHolding { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<11 { m.crown(delta: 1) }   // 11 more while it's in flight
        await calls.release()
        await m.waitForVolume()
        #expect(await calls.sent.count == 6)
    }

    /// After "Can't reach", the steps still waiting are dropped, not sent once the TV wakes.
    @Test func failedStepDropsQueuedSteps() async throws {
        let calls = FakeCalls([Self.living])
        let m = WatchModel(calls: calls, defaults: defaults())
        await m.refresh()
        await calls.hold()
        m.crown(delta: 1)
        while await !calls.isHolding { try await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<3 { m.crown(delta: 1) }
        await calls.setFailure(.tvUnreachable("Can't reach Living room. Is it on?"))
        await calls.release()
        await m.waitForVolume()
        #expect(await calls.sent.count == 1)
        #expect(m.errorLine == "Can't reach Living room. Is it on?")
    }

    /// The phone has no TV connected: say what to do, not an empty remote.
    @Test func emptyTVListShowsConnectLine() async {
        let m = WatchModel(calls: FakeCalls([]), defaults: defaults())
        await m.refresh()
        #expect(m.errorLine == "Open Ember Remote on your iPhone and connect your TV.")
        try? await Task.sleep(for: .seconds(3.5))
        #expect(m.errorLine == "Open Ember Remote on your iPhone and connect your TV.")   // stays while there's no TV
    }

    /// The first refresh failed (the phone link wasn't up yet): a press tries again instead of doing nothing.
    @Test func pressBeforeAnyTVRefreshesFirst() async {
        let calls = FakeCalls([Self.living])
        await calls.setTvsFailure(.phoneUnreachable)
        let m = WatchModel(calls: calls, defaults: defaults())
        await m.refresh()
        await calls.setTvsFailure(nil)
        await m.press(.up)
        #expect(await calls.sent == [.up])
        #expect(m.currentTV?.id == "t1")
    }

    /// Still no TV after trying: say why, never a silent no-op.
    @Test func pressWithNoTVSaysWhy() async {
        let m = WatchModel(calls: FakeCalls([]), defaults: defaults())
        await m.press(.up)
        #expect(m.errorLine == "Open Ember Remote on your iPhone and connect your TV.")
    }

    /// Tiles show the app's own artwork when the phone has it.
    @Test func refreshLoadsAppArt() async {
        let m = WatchModel(calls: FakeCalls([Self.living]), defaults: defaults())
        await m.refresh()
        await m.loadArt()
        #expect(m.art["com.plexapp.android"] == Data([1, 2, 3]))
    }

    @Test func pickerHiddenWithOneTV() async {
        let one = WatchModel(calls: FakeCalls([Self.living]), defaults: defaults())
        await one.refresh()
        #expect(!one.showsPicker)
        let two = WatchModel(calls: FakeCalls([Self.living, Self.bedroom]), defaults: defaults())
        await two.refresh()
        #expect(two.showsPicker)
    }

    @Test func unreachableTVShowsPlainLine() async {
        let calls = FakeCalls([Self.living])
        let m = WatchModel(calls: calls, defaults: defaults())
        await m.refresh()
        await calls.setFailure(.tvUnreachable("Can't reach Living room. Is it on?"))
        await m.press(.playPause)
        #expect(m.errorLine == "Can't reach Living room. Is it on?")
    }

    @Test func relayDownShowsPlainLineAndKeepsButtons() async {
        let calls = FakeCalls([Self.living])
        await calls.setTvsFailure(.unreachableRelay)
        let m = WatchModel(calls: calls, defaults: defaults())
        await m.refresh()
        #expect(m.errorLine == "Ember Relay isn't answering.")
        #expect(m.isPaired)
    }

    @Test func currentTVPersists() async {
        let d = defaults()
        let first = WatchModel(calls: FakeCalls([Self.living, Self.bedroom]), defaults: d)
        await first.refresh()
        #expect(first.currentTV?.id == "t1")
        first.select(Self.bedroom)
        let again = WatchModel(calls: FakeCalls([Self.living, Self.bedroom]), defaults: d)
        await again.refresh()
        #expect(again.currentTV?.id == "t2")
    }

    @Test func openSendsTheAppsPackage() async {
        let calls = FakeCalls([Self.living])
        let m = WatchModel(calls: calls, defaults: defaults())
        await m.refresh()
        await m.open(Self.living.apps[0])
        #expect(await calls.sent == [.openApp])
    }

    @Test func notPairedWithoutCalls() {
        #expect(!WatchModel(calls: nil, defaults: defaults()).isPaired)
    }
}
