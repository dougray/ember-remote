import Foundation
import Testing
@testable import EmberCore

/// Key-press checks against a real TV. They PRESS KEYS, so they only run
/// when EMBER_TV_KEYS=1 is set too, with someone watching the TV:
///   EMBER_TV=<addr> EMBER_TV_KEYS=1 swift test --filter HandsOn/<name>
/// Every press goes through AutomationGate, so nothing is sent unless the
/// expected app is in front.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["EMBER_TV_KEYS"] == "1"
                && ProcessInfo.processInfo.environment["EMBER_TV"] != nil),
       .serialized)
struct HandsOn {
    static let home = "com.amazon.tv.launcher"
    let address = DeviceAddress(parsing: ProcessInfo.processInfo.environment["EMBER_TV"] ?? "")!
    let client = ADBClient(runner: ProcessADBRunner(), commandTimeout: 10)
    var remote: RemoteController { RemoteController(client: client, address: address) }
    var gate: AutomationGate { AutomationGate(client: client, address: address, remote: remote) }

    func requireHome() async throws {
        let front = try await ForegroundApp.current(client: client, address: address)
        try #require(front?.package == Self.home, "home screen must be in front, got \(String(describing: front))")
    }

    @Test func singlePresses() async throws {
        try await requireHome()
        for key in [RemoteKey.right, .right, .left, .left] {
            let t = Date()
            try await gate.pressAutomated([key], requiring: Self.home)
            print("press \(key): \(String(format: "%.2f", Date().timeIntervalSince(t)))s incl. foreground check")
        }
        let t = Date()
        try await remote.press(.right)
        print("bare press: \(String(format: "%.2f", Date().timeIntervalSince(t)))s")
        try await remote.press(.left)
    }

    /// A held arrow: 30 repeats over ~1 s. The queue must stop within about
    /// one press of the key being let go.
    @Test func heldKeyBurst() async throws {
        try await requireHome()
        let counter = Counter()
        let remote = self.remote
        let q = KeyPressQueue { k in try await remote.press(k); counter.bump() }
        let start = Date()
        for _ in 0..<30 {
            q.submit(.right)
            try await Task.sleep(for: .milliseconds(33))
        }
        let released = Date()
        while !q.isIdle { try await Task.sleep(for: .milliseconds(20)) }
        let after = Date().timeIntervalSince(released)
        print("held 1 s: \(counter.value) presses sent, queue idle \(String(format: "%.2f", after))s after release (total \(String(format: "%.2f", Date().timeIntervalSince(start)))s)")
        #expect(after < 1.5)
        // Walk focus back to where it was.
        for _ in 0..<counter.value { try await gate.pressAutomated([.left], requiring: Self.home) }
    }

    @Test func launchPlexThenHome() async throws {
        try await requireHome()
        let launcher = SafeLauncher(client: client, address: address, catalog: AppCatalog(client: client, address: address))
        let outcome = try await launcher.launch("com.plexapp.android")
        print("plex: \(outcome)")
        // Only press Home if Plex really opened; never press over a PIN screen.
        try #require(outcome == .inFront)
        try await gate.pressAutomated([.home], requiring: "com.plexapp.android")
    }

    /// Opens a parental-locked app (its package in EMBER_LOCKED_APP). Expect
    /// .blocked and NO keys sent; the person watching dismisses the PIN
    /// screen with the real remote.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["EMBER_LOCKED_APP"] != nil))
    func launchLockedApp() async throws {
        try await requireHome()
        let locked = ProcessInfo.processInfo.environment["EMBER_LOCKED_APP"]!
        let launcher = SafeLauncher(client: client, address: address, catalog: AppCatalog(client: client, address: address))
        let outcome = try await launcher.launch(locked)
        print("locked app: \(outcome)")
        let raw = try await client.shell(address, ForegroundApp.command)
        print("dumpsys while blocked:\n\(raw)")
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    func bump() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}

extension HandsOn {
    /// Screenshots before and after one streamed press each way, saved to
    /// $TMPDIR for a person to compare.
    @Test func streamedPressLands() async throws {
        try await requireHome()
        let dir = FileManager.default.temporaryDirectory
        try await remote.press(.left)  // opens the stream
        try await remote.press(.right)
        try await Task.sleep(for: .milliseconds(800))
        try await client.screencap(address).write(to: dir.appending(path: "ember-a.png"))
        try await remote.press(.right)
        try await Task.sleep(for: .milliseconds(800))
        try await client.screencap(address).write(to: dir.appending(path: "ember-b.png"))
        try await remote.press(.left)
        try await Task.sleep(for: .milliseconds(800))
        try await client.screencap(address).write(to: dir.appending(path: "ember-c.png"))
        print("shots in \(dir.path)")
    }
}
