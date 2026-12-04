import CoreGraphics
import CoreVideo
import Foundation

public enum ScreenMode: String, CaseIterable, Codable, Sendable { case extend, mirror, window }
public enum AudioRoute: String, CaseIterable, Codable, Sendable { case tvSpeakers, macSpeakers }

public struct SessionOptions: Equatable, Sendable {
    public var mode: ScreenMode = .extend
    public var width = 1920
    public var height = 1080
    public var fps = 60
    public var audio: AudioRoute = .tvSpeakers
    /// A CGWindowID (UInt32), spelled out so these options build on iOS too.
    public var windowID: UInt32?
    public init() {}
}

public enum SessionState: Equatable, Sendable {
    case idle, needsPermission, installingReceiver, openingReceiver, connecting
    /// macOS is asking the user what to show on the new display.
    case waitingForDisplayChoice
    case streaming(rttMs: Int?)
    case blocked(String)
    case ended(String)
}

/// User-facing copy for the states that carry a message.
public enum SessionCopy {
    public static let pin = "The TV is asking for its PIN. Enter it with the remote, then press Start again."
    public static let homeNetworkOnly = "Second screen works on your home network only."
    public static let lost = "Lost the TV. Windows are back on your Mac."
    public static let stopped = "Stopped."
    public static let couldNotConnect = "Couldn't connect to Ember Receiver on the TV."
    public static let notLaunchable = "Couldn't open Ember Receiver on the TV."
    public static let displayNotChosen = "The TV display wasn't set up. Press Start and choose Extended Display when macOS asks."
    public static let choosePrompt = "macOS is asking what to show on the TV. Choose Extended Display, and tick Set as Default so it won't ask again."
    public static let audioFailed = "The picture is on the TV, but Mac sound couldn't be sent. Check Audio Recording permission in System Settings."
    public static func installFailed(_ why: String) -> String { "Couldn't install Ember Receiver: \(why)" }
    public static func captureFailed(_ why: String) -> String { "Couldn't capture the screen: \(why)" }
}

// The session itself is Mac-only (virtual display, screen capture, audio tap).
#if os(macOS)
// Every moving part, behind a protocol, so the session's logic can be tested.
public protocol DisplayHandle: AnyObject, Sendable {
    var displayID: CGDirectDisplayID { get }
    func waitForArrangement(timeout: Double) async -> VirtualDisplay.Arrangement
    func invalidate()
}
public protocol CaptureHandle: AnyObject, Sendable { func stop() async }
public protocol EncoderHandle: AnyObject, Sendable {
    func encode(_ pb: CVPixelBuffer, ptsMicros: UInt64)
    func requestKeyframe()
    func invalidate()
}
public protocol SenderHandle: AnyObject, Sendable {
    func start()
    func send(_ f: EncodedFrame, width: Int, height: Int)
    func sendAudioConfig(sampleRate: Int, channels: Int, asc: Data)
    func sendAudio(_ aac: Data, ptsMicros: UInt64)
    func stop()
}
public protocol AudioHandle: AnyObject, Sendable { func stop() }
public protocol ReceiverControl: Sendable {
    func isInstalled() async -> Bool
    func install() async throws
    func open() async throws -> LaunchOutcome
}

extension VirtualDisplay: DisplayHandle {
    public func waitForArrangement(timeout: Double) async -> Arrangement {
        await waitForArrangement(timeout: timeout, poll: 0.25)
    }
}
extension ScreenCapturer: CaptureHandle {}
extension VideoEncoder: EncoderHandle {}
extension StreamSender: SenderHandle {}

public struct SecondScreenDeps: Sendable {
    public typealias FrameSink = @Sendable (CVPixelBuffer, UInt64) -> Void
    public typealias AudioOut = (config: @Sendable (Int, Int, Data) -> Void, packet: @Sendable (Data, UInt64) -> Void)

    public var hasScreenPermission: @Sendable () -> Bool
    public var makeDisplay: @Sendable (Int, Int) throws -> DisplayHandle
    public var startCapture: @Sendable (CaptureSource, Int, Int, Int, @escaping FrameSink) async throws -> CaptureHandle
    public var makeEncoder: @Sendable (Int, Int, @escaping @Sendable (EncodedFrame) -> Void) throws -> EncoderHandle
    public var makeSender: @Sendable (String, Int, @escaping @Sendable (LinkEvent) -> Void) -> SenderHandle
    /// Nil when audio to the TV isn't available.
    public var startAudio: (@Sendable (@escaping @Sendable (Int, Int, Data) -> Void, @escaping @Sendable (Data, UInt64) -> Void) throws -> AudioHandle)?
    public var receiver: ReceiverControl
    public var findReceiver: @Sendable (Double) async -> DiscoveredReceiver?
    /// The host's IPv4 address if it's on the Mac's own LAN, else nil.
    /// Hostnames are resolved first.
    public var localAddress: @Sendable (String) async -> String?
    /// Where to connect if discovery never sees the receiver: the TV's
    /// address from the remote connection.
    public var fallback: DiscoveredReceiver?

    public init(hasScreenPermission: @escaping @Sendable () -> Bool,
                makeDisplay: @escaping @Sendable (Int, Int) throws -> DisplayHandle,
                startCapture: @escaping @Sendable (CaptureSource, Int, Int, Int, @escaping FrameSink) async throws -> CaptureHandle,
                makeEncoder: @escaping @Sendable (Int, Int, @escaping @Sendable (EncodedFrame) -> Void) throws -> EncoderHandle,
                makeSender: @escaping @Sendable (String, Int, @escaping @Sendable (LinkEvent) -> Void) -> SenderHandle,
                startAudio: (@Sendable (@escaping @Sendable (Int, Int, Data) -> Void, @escaping @Sendable (Data, UInt64) -> Void) throws -> AudioHandle)?,
                receiver: ReceiverControl,
                findReceiver: @escaping @Sendable (Double) async -> DiscoveredReceiver?,
                localAddress: @escaping @Sendable (String) async -> String?,
                fallback: DiscoveredReceiver?) {
        self.hasScreenPermission = hasScreenPermission
        self.makeDisplay = makeDisplay
        self.startCapture = startCapture
        self.makeEncoder = makeEncoder
        self.makeSender = makeSender
        self.startAudio = startAudio
        self.receiver = receiver
        self.findReceiver = findReceiver
        self.localAddress = localAddress
        self.fallback = fallback
    }
}

/// Runs one second-screen session: find and open the receiver, connect,
/// make the display, capture, encode, send. Tears down in an order that
/// never strands windows: the virtual display goes first.
@MainActor
public final class SecondScreenSession {
    public private(set) var state: SessionState = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    public var onStateChange: ((SessionState) -> Void)?

    private let deps: SecondScreenDeps
    private var display: DisplayHandle?
    private var capture: CaptureHandle?
    private var encoder: EncoderHandle?
    private var sender: SenderHandle?
    private var audio: AudioHandle?
    private var hello: Hello?
    private var generation = 0
    /// A problem worth telling the user that doesn't stop the session,
    /// such as sound not reaching the TV.
    public private(set) var notice: String?
    public var onNotice: ((String?) -> Void)?

    public init(deps: SecondScreenDeps) {
        self.deps = deps
    }

    public func start(_ options: SessionOptions, connectTimeout: Double = 5, choiceTimeout: Double = 60) async {
        // Every await below can outlive a Stop (or a lost link). `generation`
        // changes when that happens; `live` says whether this start still
        // owns the session. If not, it tears down whatever it just made and
        // leaves the state alone.
        generation += 1
        let gen = generation
        func live() -> Bool { gen == generation }

        guard deps.hasScreenPermission() else { state = .needsPermission; return }

        if await !deps.receiver.isInstalled() {
            guard live() else { return }
            state = .installingReceiver
            do { try await deps.receiver.install() } catch {
                if live() { state = .ended(SessionCopy.installFailed(error.localizedDescription)) }
                return
            }
        }
        guard live() else { return }

        var target = await deps.findReceiver(1.5)
        guard live() else { return }
        if target == nil {
            state = .openingReceiver
            let outcome: LaunchOutcome
            do { outcome = try await deps.receiver.open() } catch {
                if live() { state = .ended(SessionCopy.notLaunchable) }
                return
            }
            guard live() else { return }
            switch outcome {
            case .blocked: state = .blocked(SessionCopy.pin); return
            case .notLaunchable: state = .ended(SessionCopy.notLaunchable); return
            case .inFront: break
            }
            target = await deps.findReceiver(8) ?? deps.fallback
            guard live() else { return }
        }
        guard let found = target else { state = .ended(SessionCopy.couldNotConnect); return }
        guard let host = await deps.localAddress(found.host) else {
            if live() { state = .blocked(SessionCopy.homeNetworkOnly) }
            return
        }
        guard live() else { return }

        state = .connecting
        hello = nil
        let s = deps.makeSender(host, found.port) { [weak self] event in
            Task { @MainActor in self?.handle(event, generation: gen) }
        }
        sender = s
        s.start()
        let deadline = Date().addingTimeInterval(connectTimeout)
        while hello == nil, Date() < deadline, live() {
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard live() else { return }
        guard let hello else {
            await end(SessionCopy.couldNotConnect)
            return
        }

        let width = min(options.width, hello.maxWidth)
        let height = min(options.height, hello.maxHeight)
        let source: CaptureSource
        switch options.mode {
        case .extend:
            let d: DisplayHandle
            do { d = try deps.makeDisplay(width, height) } catch {
                await end(SessionCopy.captureFailed("couldn't create the TV display"))
                return
            }
            display = d
            state = .waitingForDisplayChoice
            let arrangement = await d.waitForArrangement(timeout: choiceTimeout)
            guard live() else { return }
            switch arrangement {
            case .waitingForChoice:
                await end(SessionCopy.displayNotChosen)
                return
            case .extended:
                source = .display(d.displayID)
            case .mirroring(let shown):
                // The user chose to mirror: what the TV display shows is
                // that display, so capture it directly.
                source = .display(shown)
            }
        case .mirror:
            source = .display(CGMainDisplayID())
        case .window:
            guard let id = options.windowID else {
                await end(SessionCopy.captureFailed("no window chosen"))
                return
            }
            source = .window(id)
        }

        do {
            let sender = s
            let e = try deps.makeEncoder(width, height) { frame in sender.send(frame, width: width, height: height) }
            encoder = e
            let c = try await deps.startCapture(source, width, height, options.fps) { pb, pts in e.encode(pb, ptsMicros: pts) }
            guard live() else { await c.stop(); return }
            capture = c
        } catch {
            if live() { await end(SessionCopy.captureFailed(error.localizedDescription)) }
            return
        }
        notice = nil
        if options.audio == .tvSpeakers, let startAudio = deps.startAudio {
            let sender = s
            do {
                audio = try startAudio({ rate, ch, asc in sender.sendAudioConfig(sampleRate: rate, channels: ch, asc: asc) },
                                       { aac, pts in sender.sendAudio(aac, ptsMicros: pts) })
            } catch {
                notice = SessionCopy.audioFailed
                onNotice?(notice)
            }
        }
        state = .streaming(rttMs: nil)
    }

    public func stop() async {
        await end(SessionCopy.stopped)
    }

    /// Ends the session: any start still in flight stands down.
    private func end(_ message: String) async {
        generation += 1
        await teardown()
        state = .ended(message)
    }

    private func handle(_ event: LinkEvent, generation gen: Int) {
        guard gen == generation else { return }
        switch event {
        case .connected(let h):
            hello = h
        case .rtt(let ms):
            if case .streaming = state { state = .streaming(rttMs: ms) }
        case .keyframeRequested:
            encoder?.requestKeyframe()
        case .lost:
            guard sender != nil else { return }
            Task { await end(SessionCopy.lost) }
        }
    }

    /// The display goes first so windows land back on the Mac immediately.
    private func teardown() async {
        display?.invalidate()
        display = nil
        audio?.stop()
        audio = nil
        if let c = capture { capture = nil; await c.stop() }
        encoder?.invalidate()
        encoder = nil
        sender?.stop()
        sender = nil
    }
}
#endif
