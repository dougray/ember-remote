import AppKit
import EmberCore
import Foundation
import Observation
import ScreenCaptureKit

/// Ties the second-screen session to the app: the real display, capture,
/// encoder, sender and audio, the bundled receiver APK, and settings.
@Observable @MainActor
final class SecondScreenController {
    static let receiverPackage = "org.embertv.receiver"

    var state: SessionState = .idle
    var notice: String?
    var receivers: [DiscoveredReceiver] = []
    var options: SessionOptions
    var receiverSupports4K = false
    var windows: [(id: CGWindowID, title: String)] = []

    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private var session: SecondScreenSession?
    @ObservationIgnored private var browser: ReceiverBrowser?

    init(model: AppModel) {
        self.model = model
        options = model.settings.secondScreenOptions
        let b = ReceiverBrowser { [weak self] found in Task { @MainActor in self?.receivers = found } }
        b.start()
        browser = b
    }

    var isActive: Bool {
        switch state {
        case .idle, .ended, .blocked, .needsPermission: false
        default: true
        }
    }

    func saveOptions() { model.settings.secondScreenOptions = options }

    func start() async {
        guard let tv = model.current, !isActive else { return }
        saveOptions()
        // A previous session must be fully gone before a new one connects:
        // the receiver takes one Mac at a time.
        if let old = session { session = nil; await old.stop() }
        let s = SecondScreenSession(deps: deps(for: tv))
        // Only the current session may speak for the UI.
        s.onStateChange = { [weak self, weak s] st in
            guard let self, let s, self.session === s else { return }
            self.state = st
        }
        s.onNotice = { [weak self, weak s] n in
            guard let self, let s, self.session === s else { return }
            self.notice = n
        }
        notice = nil
        session = s
        await s.start(options)
    }

    func stop() async {
        await session?.stop()
    }

    func requestPermission() {
        ScreenCapturer.requestPermission()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func refreshWindows() async {
        guard ScreenCapturer.hasPermission(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
        let me = Bundle.main.bundleIdentifier
        windows = content.windows
            .filter { $0.windowLayer == 0 && $0.owningApplication?.bundleIdentifier != me && ($0.frame.width > 200) }
            .map { (id: $0.windowID, title: [$0.owningApplication?.applicationName, $0.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")) }
    }

    private func deps(for tv: SavedDevice) -> SecondScreenDeps {
        let client = model.client
        let address = tv.address
        let serial = model.settings.displaySerial
        let name = tv.name
        let bitRate = options.width >= 3840 ? 30_000_000 : 12_000_000
        let browserReceivers = { @MainActor [weak self] in self?.receivers ?? [] }
        let note4K = { @MainActor [weak self] (supported: Bool) in self?.receiverSupports4K = supported }
        return SecondScreenDeps(
            hasScreenPermission: { ScreenCapturer.hasPermission() },
            makeDisplay: { w, h in try VirtualDisplay(name: name, width: w, height: h, serial: serial) },
            startCapture: { source, w, h, fps, sink in
                try await ScreenCapturer(source: source, width: w, height: h, fps: fps, onFrame: sink)
            },
            makeEncoder: { w, h, out in
                try VideoEncoder(width: w, height: h, bitRate: bitRate, onFrame: out)
            },
            makeSender: { host, port, onEvent in
                StreamSender(host: host, port: port, maxUnackedBytes: StreamSender.budget(bitRate: bitRate)) { e in
                    if case .connected(let hello) = e {
                        Task { @MainActor in note4K(hello.maxWidth >= 3840) }
                    }
                    onEvent(e)
                }
            },
            startAudio: { config, packet in try TVAudio(muteMac: true, onConfig: config, onPacket: packet) },
            receiver: ADBReceiverControl(client: client, address: address),
            findReceiver: { timeout in
                let deadline = Date().addingTimeInterval(timeout)
                repeat {
                    let found = await browserReceivers()
                    // Prefer the receiver on the TV Ember is controlling.
                    if let match = found.first(where: { $0.host == address.host }) ?? (found.count == 1 ? found.first : nil) {
                        return match
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                } while Date() < deadline
                return nil
            },
            localAddress: { host in await LocalNetwork.localAddress(host, localCIDRs: SubnetScanner.localIPv4CIDRs()) },
            fallback: DiscoveredReceiver(name: name, host: address.host, port: 47800))
    }
}

/// Installs and opens Ember Receiver over ADB. Opening goes through the
/// PIN-safe launcher; no keys are ever pressed.
struct ADBReceiverControl: ReceiverControl {
    let client: ADBClient
    let address: DeviceAddress

    func isInstalled() async -> Bool {
        let out = (try? await client.shell(address, "pm path \(SecondScreenController.receiverPackage)")) ?? ""
        return out.contains("package:")
    }

    func install() async throws {
        guard let apk = Bundle.main.url(forResource: "EmberReceiver", withExtension: "apk") else {
            throw ADBError.failed("Ember Receiver isn't bundled with this build of Ember.")
        }
        try await client.install(address, apk: apk)
    }

    func open() async throws -> LaunchOutcome {
        try await SafeLauncher(client: client, address: address, catalog: AppCatalog(client: client, address: address))
            .launch(SecondScreenController.receiverPackage)
    }
}
