import CoreGraphics
import CoreVideo
import Foundation
import Testing
@testable import EmberCore

/// One shared log of what the fakes were asked to do, in order.
final class Calls: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}

final class FakeDisplay: DisplayHandle, @unchecked Sendable {
    let calls: Calls; let result: VirtualDisplay.Arrangement
    init(_ calls: Calls, result: VirtualDisplay.Arrangement) { self.calls = calls; self.result = result }
    var displayID: CGDirectDisplayID { 77 }
    func waitForArrangement(timeout: Double) async -> VirtualDisplay.Arrangement { result }
    func invalidate() { calls.add("display.invalidate") }
}

final class FakeCapture: CaptureHandle, @unchecked Sendable {
    let calls: Calls
    init(_ calls: Calls) { self.calls = calls }
    func stop() async { calls.add("capture.stop") }
}

final class FakeEncoder: EncoderHandle, @unchecked Sendable {
    let calls: Calls
    init(_ calls: Calls) { self.calls = calls }
    func encode(_ pb: CVPixelBuffer, ptsMicros: UInt64) {}
    func requestKeyframe() { calls.add("encoder.keyframe") }
    func invalidate() { calls.add("encoder.invalidate") }
}

final class FakeSender: SenderHandle, @unchecked Sendable {
    let calls: Calls
    var onEvent: (@Sendable (LinkEvent) -> Void)?
    var hello: Hello? = Hello(version: 1, name: "tv.example", maxWidth: 1920, maxHeight: 1080, hevc: false)
    init(_ calls: Calls) { self.calls = calls }
    func start() { calls.add("sender.start"); if let hello { onEvent?(.connected(hello)) } }
    func send(_ f: EncodedFrame, width: Int, height: Int) {}
    func sendAudioConfig(sampleRate: Int, channels: Int, asc: Data) { calls.add("sender.audioConfig") }
    func sendAudio(_ aac: Data, ptsMicros: UInt64) {}
    func stop() { calls.add("sender.stop") }
}

final class FakeReceiverControl: ReceiverControl, @unchecked Sendable {
    let calls: Calls
    var installed = true
    var launch: LaunchOutcome = .inFront
    var openDelay: Double = 0
    init(_ calls: Calls) { self.calls = calls }
    func isInstalled() async -> Bool { installed }
    func install() async throws { calls.add("receiver.install"); installed = true }
    func open() async throws -> LaunchOutcome {
        calls.add("receiver.open")
        if openDelay > 0 { try? await Task.sleep(for: .seconds(openDelay)) }
        return launch
    }
}

final class FakeAudio: AudioHandle, @unchecked Sendable {
    let calls: Calls
    init(_ calls: Calls) { self.calls = calls }
    func stop() { calls.add("audio.stop") }
}

final class Rig: @unchecked Sendable {
    let calls = Calls()
    var permission = true
    var arrangement: VirtualDisplay.Arrangement = .extended
    var discovered: [DiscoveredReceiver?] = [DiscoveredReceiver(name: "tv.example", host: "192.0.2.40", port: 47800)]
    var sender: FakeSender!
    var receiver: FakeReceiverControl!
    var states: [SessionState] = []
    var capturedSource: CaptureSource?
    var senderHost: String?
    var encoderSize: (Int, Int)?
    var captureDelay: Double = 0
    var audioFails = false

    @MainActor func session() -> SecondScreenSession {
        receiver = FakeReceiverControl(calls)
        sender = FakeSender(calls)
        let deps = SecondScreenDeps(
            hasScreenPermission: { [unowned self] in self.permission },
            makeDisplay: { [unowned self] w, h in self.calls.add("display.make \(w)x\(h)"); return FakeDisplay(self.calls, result: self.arrangement) },
            startCapture: { [unowned self] source, w, h, fps, _ in
                self.capturedSource = source
                self.calls.add("capture.start")
                if self.captureDelay > 0 { try? await Task.sleep(for: .seconds(self.captureDelay)) }
                return FakeCapture(self.calls)
            },
            makeEncoder: { [unowned self] w, h, _ in self.encoderSize = (w, h); self.calls.add("encoder.make"); return FakeEncoder(self.calls) },
            makeSender: { [unowned self] host, port, onEvent in self.senderHost = host; self.sender.onEvent = onEvent; return self.sender },
            startAudio: { [unowned self] _, _ in
                if self.audioFails { throw AudioError.tapFailed(-1) }
                self.calls.add("audio.start")
                return FakeAudio(self.calls)
            },
            receiver: receiver,
            findReceiver: { [unowned self] _ in self.discovered.isEmpty ? nil : self.discovered.removeFirst() },
            localAddress: { host in LocalNetwork.isLocal(host, localCIDRs: ["192.0.2.0/24"]) ? host : nil },
            fallback: DiscoveredReceiver(name: "tv.example", host: "192.0.2.40", port: 47800))
        let s = SecondScreenSession(deps: deps)
        s.onStateChange = { [unowned self] state in self.states.append(state) }
        return s
    }
}

@MainActor @Suite struct SecondScreenSessionTests {
    @Test func noPermissionCreatesNoDisplay() async {
        let rig = Rig(); rig.permission = false
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(s.state == .needsPermission)
        #expect(!rig.calls.all.contains { $0.hasPrefix("display.make") })
    }

    @Test func extendStreamsFromTheNewDisplay() async {
        let rig = Rig()
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(s.state == .streaming(rttMs: nil))
        #expect(rig.capturedSource == .display(77))
        #expect(rig.calls.all.prefix(2) == ["sender.start", "display.make 1920x1080"])
    }

    @Test func receiverMissingInstallsThenLaunches() async {
        let rig = Rig()
        rig.discovered = [nil, DiscoveredReceiver(name: "tv.example", host: "192.0.2.40", port: 47800)]
        let s = rig.session()
        rig.receiver.installed = false
        await s.start(SessionOptions())
        #expect(rig.states.prefix(3) == [.installingReceiver, .openingReceiver, .connecting])
        #expect(s.state == .streaming(rttMs: nil))
        #expect(rig.calls.all.prefix(2) == ["receiver.install", "receiver.open"])
    }

    @Test func pinBlockedShowsMessage() async {
        let rig = Rig(); rig.discovered = [nil]
        let s = rig.session()
        rig.receiver.launch = .blocked(nil)
        await s.start(SessionOptions())
        #expect(s.state == .blocked(SessionCopy.pin))
        #expect(!rig.calls.all.contains { $0.hasPrefix("display.make") })
    }

    @Test func fallsBackToADBHostWhenNotDiscovered() async {
        let rig = Rig(); rig.discovered = [nil, nil]
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(rig.senderHost == "192.0.2.40")
        #expect(s.state == .streaming(rttMs: nil))
    }

    @Test func tailscaleHostRefused() async {
        let rig = Rig(); rig.discovered = [DiscoveredReceiver(name: "tv", host: "100.64.0.1", port: 47800)]
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(s.state == .blocked(SessionCopy.homeNetworkOnly))
        #expect(rig.calls.all.isEmpty)
    }

    @Test func receiverThatNeverSaysHelloEnds() async {
        let rig = Rig()
        let s = rig.session()
        rig.sender.hello = nil
        await s.start(SessionOptions(), connectTimeout: 0.1)
        #expect(s.state == .ended(SessionCopy.couldNotConnect))
        #expect(rig.calls.all.contains("sender.stop"))
    }

    @Test func linkLossTearsDownDisplayFirst() async {
        let rig = Rig()
        let s = rig.session()
        await s.start(SessionOptions())
        rig.sender.onEvent?(.lost("timeout"))
        await eventually { s.state == .ended(SessionCopy.lost) && rig.calls.all.contains("capture.stop") }
        #expect(s.state == .ended(SessionCopy.lost))
        let calls = rig.calls.all
        let d = calls.firstIndex(of: "display.invalidate"), c = calls.firstIndex(of: "capture.stop")
        #expect(d != nil && c != nil && d! < c!)
    }

    @Test func waitingForChoiceThenCancelledEnds() async {
        let rig = Rig(); rig.arrangement = .waitingForChoice
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(rig.states.contains(.waitingForDisplayChoice))
        #expect(s.state == .ended(SessionCopy.displayNotChosen))
        #expect(rig.calls.all.contains("display.invalidate"))
        #expect(!rig.calls.all.contains("capture.start"))
    }

    @Test func mirrorModeMakesNoDisplay() async {
        let rig = Rig()
        let s = rig.session()
        var o = SessionOptions(); o.mode = .mirror
        await s.start(o)
        #expect(rig.capturedSource == .display(CGMainDisplayID()))
        #expect(!rig.calls.all.contains { $0.hasPrefix("display.make") })
    }

    @Test func windowModeCapturesThatWindow() async {
        let rig = Rig()
        let s = rig.session()
        var o = SessionOptions(); o.mode = .window; o.windowID = 4242
        await s.start(o)
        #expect(rig.capturedSource == .window(4242))
    }

    @Test func resolutionCappedByReceiver() async {
        let rig = Rig()
        let s = rig.session()
        var o = SessionOptions(); o.width = 3840; o.height = 2160
        await s.start(o)
        #expect(rig.encoderSize! == (1920, 1080))
    }

    @Test func keyframeRequestForwarded() async {
        let rig = Rig()
        let s = rig.session()
        await s.start(SessionOptions())
        rig.sender.onEvent?(.keyframeRequested)
        await eventually { rig.calls.all.contains("encoder.keyframe") }
        #expect(rig.calls.all.contains("encoder.keyframe"))
    }

    @Test func rttShownWhileStreaming() async {
        let rig = Rig()
        let s = rig.session()
        await s.start(SessionOptions())
        rig.sender.onEvent?(.rtt(milliseconds: 12))
        await eventually { s.state == .streaming(rttMs: 12) }
        #expect(s.state == .streaming(rttMs: 12))
    }

    @Test func stopDuringOpeningPreventsStreaming() async {
        let rig = Rig(); rig.discovered = [nil, DiscoveredReceiver(name: "tv.example", host: "192.0.2.40", port: 47800)]
        let s = rig.session()
        rig.receiver.openDelay = 1
        let starting = Task { await s.start(SessionOptions()) }
        await eventually { rig.calls.all.contains("receiver.open") }
        await s.stop()
        await starting.value
        #expect(s.state == .ended(SessionCopy.stopped))
        #expect(!rig.calls.all.contains { $0.hasPrefix("display.make") || $0 == "capture.start" || $0 == "sender.start" })
    }

    @Test func lostDuringCaptureStartStopsCaptureAndNeverStartsAudio() async {
        let rig = Rig(); rig.captureDelay = 1
        let s = rig.session()
        let starting = Task { await s.start(SessionOptions()) }
        await eventually { rig.calls.all.contains("capture.start") }
        rig.sender.onEvent?(.lost("timeout"))
        await starting.value
        await eventually { rig.calls.all.contains("capture.stop") }
        #expect(s.state == .ended(SessionCopy.lost))
        let calls = rig.calls.all
        #expect(calls.contains("capture.stop"))
        #expect(!calls.contains("audio.start") || calls.contains("audio.stop"))
    }

    @Test func stopDuringDisplayChoiceIsNotOverwritten() async {
        let rig = Rig(); rig.arrangement = .waitingForChoice
        let s = rig.session()
        let starting = Task { await s.start(SessionOptions(), choiceTimeout: 1) }
        await eventually { rig.states.contains(.waitingForDisplayChoice) }
        await s.stop()
        await starting.value
        #expect(s.state == .ended(SessionCopy.stopped))
    }

    @Test func audioStartsWhenTVSpeakersChosen() async {
        let rig = Rig()
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(rig.calls.all.contains("audio.start"))
        await s.stop()
        #expect(rig.calls.all.contains("audio.stop"))
    }

    @Test func mirroredChoiceCapturesTheMirroredDisplay() async {
        let rig = Rig(); rig.arrangement = .mirroring(1)
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(rig.capturedSource == .display(1))
        #expect(s.state == .streaming(rttMs: nil))
    }

    @Test func audioFailureIsReportedButPictureStays() async {
        let rig = Rig(); rig.audioFails = true
        let s = rig.session()
        await s.start(SessionOptions())
        #expect(s.state == .streaming(rttMs: nil))
        #expect(s.notice == SessionCopy.audioFailed)
    }

    @Test func stopSendsByeAndRemovesDisplay() async {
        let rig = Rig()
        let s = rig.session()
        await s.start(SessionOptions())
        await s.stop()
        #expect(s.state == .ended(SessionCopy.stopped))
        #expect(rig.calls.all.contains("sender.stop"))
        #expect(rig.calls.all.contains("display.invalidate"))
        #expect(rig.calls.all.contains("encoder.invalidate"))
    }
}
