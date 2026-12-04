import Foundation
import Security
import Testing
@testable import EmberCore

@Suite(.serialized) struct NativeADBTests {
    nonisolated(unsafe) static let key = makeTestKey()   // SecKey is immutable
    var keys: ADBKeys { ADBKeys(privateKey: Self.key) }

    @Test func handshakeWithKnownKey() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.trusted = SecKeyCopyPublicKey(Self.key)
        await d.waitReady()
        let c = ADBConnection(host: "127.0.0.1", port: d.port, keys: keys, timeout: 3)
        #expect(try await c.open() == .connected)
    }

    /// First connect from the phone: the TV asks "Allow USB debugging?".
    /// open() says so straight away, and the connection completes when the
    /// user taps Allow, however long that takes.
    @Test func waitsForUserToAllow() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.allowAfter = 0.5
        await d.waitReady()
        let c = ADBConnection(host: "127.0.0.1", port: d.port, keys: keys, timeout: 0.2)
        #expect(try await c.open() == .needsAllowOnTV)
        #expect(await c.waitForAllow() == .connected)
        #expect(await c.state == .connected)
        #expect(d.offeredKey?.hasSuffix(" \(ADBKeys.keyName)\0") == true)   // the TV was offered our key
    }

    /// No TV at the address: "not reachable" quickly, never a hang.
    @Test func connectTimesOut() async throws {
        let start = Date()
        let c = ADBConnection(host: "192.0.2.1", port: 5555, keys: keys, timeout: 1)
        await #expect(throws: ADBError.self) { try await c.open() }
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func refusedIsUnreachable() async throws {
        let d = try FakeADBD(); await d.waitReady(); let port = d.port; d.stop()
        try await Task.sleep(for: .milliseconds(100))
        let c = ADBConnection(host: "127.0.0.1", port: port, keys: keys, timeout: 2)
        do { _ = try await c.open(); Issue.record("connected to nothing") }
        catch let e as ADBError { if case .unreachable = e {} else { Issue.record("wrong error \(e)") } }
    }

    // MARK: Streams (Task 3)

    func connected(_ d: FakeADBD) async throws -> ADBConnection {
        d.trusted = SecKeyCopyPublicKey(Self.key)
        await d.waitReady()
        let c = ADBConnection(host: "127.0.0.1", port: d.port, keys: keys, timeout: 3)
        #expect(try await c.open() == .connected)
        return c
    }

    @Test func shellReturnsOutput() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.services["shell:echo hi"] = Data("hi\n".utf8)
        let c = try await connected(d)
        #expect(try await c.run("shell:echo hi", timeout: 3) == Data("hi\n".utf8))
    }

    /// A screenshot or live-view stream: megabytes in many WRTEs, in order.
    @Test func execOutReassemblesLargePayload() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        var big = Data(count: 3 << 20)
        for i in big.indices { big[i] = UInt8(truncatingIfNeeded: i &* 31 &+ i >> 9) }
        d.services["exec:screencap -p"] = big
        d.chunk = 4096
        let c = try await connected(d)
        let got = try await c.run("exec:screencap -p", timeout: 20)
        #expect(got.count == big.count)
        #expect(got == big)
    }

    /// The fast key path: a long-lived `cat` into the input device.
    @Test func persistentInputWrites() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        let c = try await connected(d)
        let pipe = try await c.openWritable("exec:cat > /dev/null")
        var sent = Data()
        for i in 0..<50 {
            let event = Data(repeating: UInt8(i), count: 64)
            sent.append(event)
            try pipe.write(event)
        }
        let deadline = Date().addingTimeInterval(3)
        while d.written("exec:cat > /dev/null").count < sent.count, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(d.written("exec:cat > /dev/null") == sent)
        pipe.close()
    }

    @Test func twoStreamsAtOnce() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.services["shell:a"] = Data(repeating: 1, count: 20_000)
        d.services["shell:b"] = Data(repeating: 2, count: 30_000)
        d.chunk = 1000
        let c = try await connected(d)
        async let a = c.run("shell:a", timeout: 5)
        async let b = c.run("shell:b", timeout: 5)
        let (ra, rb) = try await (a, b)
        #expect(ra == Data(repeating: 1, count: 20_000))
        #expect(rb == Data(repeating: 2, count: 30_000))
    }

    // MARK: NativeADBRunner (Task 3)

    func runner(_ d: FakeADBD) async -> (NativeADBRunner, String) {
        d.trusted = SecKeyCopyPublicKey(Self.key)
        await d.waitReady()
        return (NativeADBRunner(keys: keys), "127.0.0.1:\(d.port)")
    }

    /// adb's shell reports the command's exit status; so must this.
    @Test func shellCarriesExitStatus() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.services[NativeADBRunner.shellService("echo hi")] = Data("hi\n\u{1e}0".utf8)
        d.services[NativeADBRunner.shellService("mkdir /nope")] = Data("mkdir: '/nope': Permission denied\n\u{1e}1".utf8)
        let (r, serial) = await runner(d)
        _ = try await r.run(["connect", serial], timeout: 3)
        let ok = try await r.run(["-s", serial, "shell", "echo hi"], timeout: 3)
        #expect(ok.text == "hi\n")
        #expect(ok.exitCode == 0)
        let bad = try await r.run(["-s", serial, "shell", "mkdir /nope"], timeout: 3)
        #expect(bad.exitCode == 1)
        #expect(bad.text.contains("Permission denied"))
    }

    /// The phone slept and the socket died: the next call reconnects by itself.
    @Test func reconnectsAfterSocketDrop() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.services[NativeADBRunner.shellService("echo hi")] = Data("hi\n\u{1e}0".utf8)
        let (r, serial) = await runner(d)
        _ = try await r.run(["connect", serial], timeout: 3)
        #expect(try await r.run(["-s", serial, "shell", "echo hi"], timeout: 3).text == "hi\n")
        d.dropAll()
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await r.run(["-s", serial, "shell", "echo hi"], timeout: 3).text == "hi\n")
    }

    @Test func devicesShowsUnauthorizedUntilAllow() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.allowAfter = nil
        await d.waitReady()
        let r = NativeADBRunner(keys: keys)
        let serial = "127.0.0.1:\(d.port)"
        let out = try await r.run(["connect", serial], timeout: 2)
        #expect(out.text.contains("connected to \(serial)"))
        #expect(try await r.run(["devices"], timeout: 2).text.contains("\(serial)\tunauthorized"))
    }

    @Test func connectToNothingSaysFailed() async throws {
        let r = NativeADBRunner(keys: keys)
        let out = try await r.run(["connect", "192.0.2.1:5555"], timeout: 1)
        #expect(out.text.lowercased().contains("failed to connect"))
    }

    /// The Mac's ADBClient, unchanged, on top of the native runner.
    @Test func runnerMapsADBClientArgs() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.services[NativeADBRunner.shellService("echo hi")] = Data("hi\n\u{1e}0".utf8)
        let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3])
        d.services["exec:screencap -p"] = Data("Init wrapper sys mutex\n".utf8) + png
        let (r, _) = await runner(d)
        let client = ADBClient(runner: r)
        let tv = DeviceAddress(host: "127.0.0.1", port: d.port)
        #expect(await client.connect(tv) == .connected)
        #expect(try await client.shell(tv, "echo hi") == "hi\n")
        #expect(try await client.screencap(tv) == png)
    }

    /// Key presses written before the stream finishes opening still arrive, in order.
    @Test func deferredPipeKeepsOrder() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        let (r, serial) = await runner(d)
        _ = try await r.run(["connect", serial], timeout: 3)
        let pipe = try r.openInput(["-s", serial, "exec-in", "cat > /dev/null"])
        var sent = Data()
        for i in 0..<40 {
            let e = Data(repeating: UInt8(i), count: 16)
            sent.append(e)
            try pipe.write(e)
            if i % 7 == 0 { try await Task.sleep(for: .milliseconds(3)) }
        }
        let deadline = Date().addingTimeInterval(3)
        while d.written("exec:cat > /dev/null").count < sent.count, Date() < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(d.written("exec:cat > /dev/null") == sent)
    }

    // MARK: Install (Task 4)

    /// An APK bigger than one sync chunk goes out as SEND, DATA×4 (64 KB max each), DONE.
    @Test func syncPushChunks() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        let c = try await connected(d)
        var apk = Data(count: 200 * 1024)
        for i in apk.indices { apk[i] = UInt8(truncatingIfNeeded: i &* 7 &+ i >> 11) }
        try await ADBSync.push(apk, to: "/data/local/tmp/x.apk", on: c)
        let got = try #require(d.pushed("/data/local/tmp/x.apk"))
        #expect(got.data == apk)
        #expect(got.packets == [65536, 65536, 65536, 8192])   // 204,800 bytes
        #expect(got.mode == 0o100644)
    }

    @Test func syncFailureThrows() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.syncFailure = "No space left on device"
        let c = try await connected(d)
        await #expect(throws: ADBError.failed("No space left on device")) {
            try await ADBSync.push(Data(count: 10), to: "/data/local/tmp/x.apk", on: c)
        }
    }

    func installFake(_ pmSays: String) async throws -> (FakeADBD, ADBClient, DeviceAddress, URL) {
        let d = try FakeADBD()
        d.responder = { service in
            if service.contains("pm install -r /data/local/tmp/ember-") { return Data("\(pmSays)\n\u{1e}\(pmSays.hasPrefix("Success") ? 0 : 1)".utf8) }
            if service.contains("rm -f /data/local/tmp/ember-") { return Data("\u{1e}0".utf8) }
            return nil
        }
        let (r, _) = await runner(d)
        let apk = FileManager.default.temporaryDirectory.appending(path: "ember-test-\(UUID().uuidString).apk")
        try Data(repeating: 3, count: 70_000).write(to: apk)
        return (d, ADBClient(runner: r), DeviceAddress(host: "127.0.0.1", port: d.port), apk)
    }

    /// Same contract as the Mac: pm's Failure [...] comes back as the error.
    @Test func installReportsFailure() async throws {
        let (d, client, tv, apk) = try await installFake("Failure [INSTALL_FAILED_VERSION_DOWNGRADE]")
        defer { d.stop(); try? FileManager.default.removeItem(at: apk) }
        #expect(await client.connect(tv) == .connected)
        await #expect(throws: ADBError.failed("Failure [INSTALL_FAILED_VERSION_DOWNGRADE]")) { try await client.install(tv, apk: apk) }
    }

    @Test func installSucceedsAndCleansUp() async throws {
        let (d, client, tv, apk) = try await installFake("Success")
        defer { d.stop(); try? FileManager.default.removeItem(at: apk) }
        #expect(await client.connect(tv) == .connected)
        try await client.install(tv, apk: apk)
        let log = d.shellLog
        #expect(log.contains { $0.contains("pm install -r /data/local/tmp/ember-") })
        #expect(log.last?.contains("rm -f /data/local/tmp/ember-") == true)
    }

    /// The live view's health probe: `adb -s X get-state` says "device" while connected.
    @Test func getStateSaysDevice() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        let (r, serial) = await runner(d)
        _ = try await r.run(["connect", serial], timeout: 3)
        #expect(try await r.run(["-s", serial, "get-state"], timeout: 3).text.trimmingCharacters(in: .whitespacesAndNewlines) == "device")
        d.dropAll()                       // the phone slept: the probe reconnects instead of giving up
        try await Task.sleep(for: .milliseconds(150))
        #expect(try await r.run(["-s", serial, "get-state"], timeout: 3).text.trimmingCharacters(in: .whitespacesAndNewlines) == "device")
        d.stop()
        try await Task.sleep(for: .milliseconds(150))
        let after = try? await r.run(["-s", serial, "get-state"], timeout: 1)
        #expect(after?.text.contains("device") != true)
    }

    // MARK: Review fixes

    /// A big APK over a slow link: the limit is on progress, not the whole copy.
    @Test func slowPushIsNotCutOff() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        let c = try await connected(d)
        d.okayDelay = 0.15                                   // each 256 KB write acknowledged slowly
        let apk = Data(repeating: 7, count: 2 << 20)         // 2 MB: ~8 writes, ~1.2 s in all
        try await ADBSync.push(apk, to: "/data/local/tmp/big.apk", on: c, stallTimeout: 0.6)
        #expect(d.pushed("/data/local/tmp/big.apk")?.data == apk)
    }

    @Test func stalledPushFails() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        let c = try await connected(d)
        d.okayDelay = 2
        await #expect(throws: ADBError.self) {
            try await ADBSync.push(Data(repeating: 1, count: 1 << 20), to: "/data/local/tmp/s.apk", on: c, stallTimeout: 0.4)
        }
    }

    /// A command that reached the TV and then timed out is never sent again
    /// (a typed digit or a Select must not repeat, e.g. on a PIN screen).
    @Test func timedOutShellIsNotRerun() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.hangPrefixes = [NativeADBRunner.shellService("input keyevent 23")]
        let (r, serial) = await runner(d)
        _ = try await r.run(["connect", serial], timeout: 3)
        await #expect(throws: ADBError.self) { try await r.run(["-s", serial, "shell", "input keyevent 23"], timeout: 0.5) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(d.shellLog.filter { $0.contains("input keyevent 23") }.count == 1)
    }

    @Test func installIsNotRerun() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.hangPrefixes = ["shell:pm install -r /data/local/tmp/ember-"]
        let (r, serial) = await runner(d)
        _ = try await r.run(["connect", serial], timeout: 3)
        let apk = FileManager.default.temporaryDirectory.appending(path: "ember-hang-\(UUID().uuidString).apk")
        try Data(repeating: 2, count: 1000).write(to: apk)
        defer { try? FileManager.default.removeItem(at: apk) }
        await #expect(throws: ADBError.self) { try await r.run(["-s", serial, "install", "-r", apk.path], timeout: 0.5) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(d.shellLog.filter { $0.contains("pm install") }.count == 1)
        #expect(d.shellLog.last?.contains("rm -f /data/local/tmp/ember-") == true)   // the copy is cleaned up anyway
    }

    /// Wi-Fi gone mid-session: the connection is declared dead within a few
    /// seconds, and queued key presses are thrown away, never sent later.
    @Test func silentTVIsDroppedAndKeysDiscarded() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        let c = try await connected(d)
        await c.setAckTimeout(0.5)
        let pipe = try await c.openWritable("exec:cat > /dev/null")
        d.silenceExisting()
        for _ in 0..<5 { try? pipe.write(Data(repeating: 9, count: 16)) }
        let deadline = Date().addingTimeInterval(3)
        while await c.state == .connected, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        if case .unreachable = await c.state {} else { Issue.record("still connected to a silent TV") }
        #expect(throws: ADBError.self) { try pipe.write(Data(repeating: 1, count: 16)) }
        #expect((pipe as? NativeInputPipe)?.queuedCount == 0)
    }

    /// The socket died while the phone slept (no FIN, no answer): the next
    /// command is never acknowledged, so it reconnects and runs it once.
    @Test func staleSocketReconnectsSilently() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.services[NativeADBRunner.shellService("echo hi")] = Data("hi\n\u{1e}0".utf8)
        await d.waitReady()
        d.trusted = SecKeyCopyPublicKey(Self.key)
        let r = NativeADBRunner(keys: keys, ackTimeout: 0.5)
        let serial = "127.0.0.1:\(d.port)"
        _ = try await r.run(["connect", serial], timeout: 3)
        d.silenceExisting()
        let start = Date()
        #expect(try await r.run(["-s", serial, "shell", "echo hi"], timeout: 5).text == "hi\n")
        #expect(Date().timeIntervalSince(start) < 3)
        #expect(d.shellLog.filter { $0.contains("echo hi") }.count == 1)   // the silent socket never ran it
    }

    /// Two parts of the app connecting at once share one connection (and one Allow prompt).
    @Test func concurrentCallersShareOneConnection() async throws {
        let d = try FakeADBD(); defer { d.stop() }
        d.services[NativeADBRunner.shellService("echo hi")] = Data("hi\n\u{1e}0".utf8)
        let (r, serial) = await runner(d)
        try await withThrowingTaskGroup(of: Void.self) { g in
            for _ in 0..<5 { g.addTask { _ = try await r.run(["-s", serial, "shell", "echo hi"], timeout: 3) } }
            try await g.waitForAll()
        }
        #expect(d.accepted == 1)
    }
}
