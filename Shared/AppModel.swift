import Foundation
import Observation
import EmberCore
#if os(iOS)
import ImageIO
import RelayKit
#endif

/// The app's single source of truth: which TV, its connection state, and
/// every action the views can take.
@Observable @MainActor
final class AppModel {
    let settings = SettingsStore()
    #if os(macOS)
    let runner: ADBRunner = ProcessADBRunner()
    #else
    let runner: ADBRunner = NativeADBRunner(keys: ADBKeys.forThisDevice())
    #endif
    let client: ADBClient

    var devices: [SavedDevice]
    var current: SavedDevice?
    var pairing: PairingState?
    /// The banner. Nil when everything is fine.
    var statusMessage: String?
    var apps: [TVApp] = []
    enum AppsState { case idle, loading, failed }
    var appsState: AppsState = .idle
    let art = AppArtStore()

    #if os(macOS)
    @ObservationIgnored var mediaKeys: MediaKeyBridge?
    #endif
    @ObservationIgnored private var keyQueue: KeyPressQueue?

    init() {
        client = ADBClient(runner: runner)
        devices = settings.devices
        current = devices.first { $0.id == settings.currentDeviceID } ?? devices.first
        #if os(macOS)
        mediaKeys = MediaKeyBridge(model: self)
        #endif
        if let current { Task { await connect(current.address) } }
    }

    var isConnected: Bool { pairing == .connected }

    /// What the banner says about the connection, when it needs saying.
    var pairingMessage: String? {
        switch pairing {
        case .needsAllowOnTV: "Look at your TV and choose Allow. Tick ‘Always allow from this computer’."
        case .connecting: "Connecting to the TV…"
        case .adbMissing: ADBError.adbNotFound.userMessage
        case .unreachable: "Can't reach the TV. Check it's on, on the same network, and ADB debugging is on (Settings → My Fire TV → Developer options)."
        default: nil
        }
    }

    /// Media keys belong to the TV only while one is connected; otherwise
    /// the Mac's music apps keep them.
    func updateMediaKeys() {
        #if os(macOS)
        mediaKeys?.apply(enabled: settings.mediaKeysEnabled && isConnected)
        #endif
    }

    private var remote: RemoteController? {
        current.map { RemoteController(client: client, address: $0.address) }
    }

    // MARK: Connection

    func connect(_ address: DeviceAddress) async {
        pairing = .connecting
        pairing = await client.connect(address)
        if pairing == .needsAllowOnTV {
            // Polls until Allow is chosen or the user switches TV.
            pairing = await client.waitForAuthorization(address)
        }
        updateMediaKeys()
        guard pairing == .connected else { return }
        statusMessage = nil
        if !devices.contains(where: { $0.address == address }) {
            let name = (try? await client.deviceName(address)) ?? address.host
            devices.append(SavedDevice(id: UUID(), name: name, address: address))
            settings.devices = devices
        } else if let i = devices.firstIndex(where: { $0.address == address }),
                  let model = try? await client.deviceModel(address), devices[i].name == model,
                  let name = try? await client.deviceName(address), name != model {
            // Saved by an older version under its model code: use the TV's own name.
            devices[i].name = name
            settings.devices = devices
        }
        select(devices.first { $0.address == address })
        await refreshApps()
    }

    func select(_ device: SavedDevice?) {
        current = device
        settings.currentDeviceID = device?.id
    }

    func switchTo(_ device: SavedDevice) async {
        select(device)
        keyQueue = nil
        apps = []
        await connect(device.address)
    }

    func forget(_ device: SavedDevice) {
        devices.removeAll { $0.id == device.id }
        settings.devices = devices
        if current?.id == device.id {
            select(devices.first)
            pairing = nil
        }
    }

    // MARK: Watch

    #if os(iOS)
    /// What the watch sees: the connected TV and its apps (pinned ones, or
    /// the first 12). Empty when no TV is connected.
    func bridgeTVs() async -> [RelayTV] {
        await awaitConnection()
        guard let current, isConnected else { return [] }
        let pinned = settings.pinnedApps
        let chosen = pinned.isEmpty ? Array(apps.prefix(12)) : apps.filter { pinned.contains($0.id) }
        return [RelayTV(id: current.id.uuidString, name: current.name, accent: "red", reachable: true,
                        apps: chosen.map { RelayApp(label: art.label(for: $0), package: $0.id) })]
    }

    /// Runs a watch command on the connected TV. Throws so the watch can say why.
    func bridgeSend(_ command: RelayCommand, package: String?) async throws {
        await awaitConnection()
        guard let current, let remote, isConnected else { throw RelayError.noTV }
        do {
            switch command {
            case .power: try await remote.power()
            case .openApp:
                guard let package else { throw RelayError.forbidden }
                let catalog = AppCatalog(client: client, address: current.address)
                // Short settle: the watch hears back fast, and the app keeps opening on the TV.
                _ = try await SafeLauncher(client: client, address: current.address, catalog: catalog,
                                           settleTimeout: 0.5).launch(package)
            default:
                guard let key = Self.remoteKey(for: command) else { throw RelayError.forbidden }
                try await remote.press(key)
            }
        } catch let e as RelayError {
            throw e
        } catch {
            throw RelayError.tvUnreachable("Can't reach \(current.name). Is it on?")
        }
    }

    /// An app's red-and-black tile picture for the watch: a small JPEG, well
    /// under a WatchConnectivity message's size limit. Nil when there's none yet.
    func bridgeArt(_ package: String) -> Data? {
        guard let image = art.images[package] else { return nil }
        let width = 220, height = max(1, Int(Double(image.height) * 220 / Double(max(1, image.width))))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, small, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// When the watch wakes this app from closed, the TV connection is still
    /// being made: wait for it briefly instead of telling the watch there's no TV.
    func awaitConnection(_ seconds: Double = 2.5) async {
        guard current != nil, !isConnected else { return }
        _ = await waitUntil(timeout: seconds) { await MainActor.run { self.isConnected || !self.connectionPending } }
    }

    private var connectionPending: Bool { pairing == nil || pairing == .connecting }

    nonisolated static func remoteKey(for command: RelayCommand) -> RemoteKey? {
        switch command {
        case .playPause: .playPause
        case .volumeUp: .volumeUp
        case .volumeDown: .volumeDown
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .ok: .select
        case .back: .back
        case .home: .home
        case .power, .openApp: nil
        }
    }
    #endif

    // MARK: Remote

    /// Presses go out one at a time with at most one waiting, so a held key
    /// can't build a backlog (see KeyPressQueue).
    func press(_ key: RemoteKey, isRepeat: Bool = false) {
        if keyQueue == nil, let remote {
            keyQueue = KeyPressQueue(onError: { [weak self] error in
                Task { @MainActor in self?.report(error) }
            }, press: { key in try await remote.press(key) })
        }
        keyQueue?.submit(key, isRepeat: isRepeat)
    }

    func type(_ text: String) async {
        guard let remote else { return }
        await run { try await remote.type(text) }
    }

    func openTVSettings() async {
        guard let remote else { return }
        await run { try await remote.openSettings() }
    }

    func forceStop() async {
        guard let remote else { return }
        await run { try await remote.forceStopForegroundApp() }
    }

    func relaunch() async {
        guard let remote else { return }
        await run {
            if case .blocked = try await remote.relaunchForegroundApp() {
                throw LaunchBlocked()
            }
        }
    }

    // MARK: Apps

    func refreshApps() async {
        guard let current else { return }
        appsState = .loading
        do {
            apps = try await AppCatalog(client: client, address: current.address).installedApps()
            appsState = .idle
        } catch {
            appsState = .failed
            report(error)
            return
        }
        // aapt if the Mac has it, else Ember's own reader (always on iPhone).
        await art.refresh(apps, loader: AppArtLoader(client: client, address: current.address))
    }

    @discardableResult
    func launch(_ package: String) async -> LaunchOutcome? {
        guard let current else { return nil }
        let catalog = AppCatalog(client: client, address: current.address)
        let launcher = SafeLauncher(client: client, address: current.address, catalog: catalog)
        var outcome: LaunchOutcome?
        await run {
            outcome = try await launcher.launch(package)
            switch outcome {
            case .blocked: throw LaunchBlocked()
            case .notLaunchable: throw NotLaunchable()
            default: break
            }
        }
        return outcome
    }

    func install(_ apk: URL) async -> Bool {
        guard let current else { return false }
        var ok = false
        await run {
            try await self.client.install(current.address, apk: apk)
            ok = true
        }
        if ok {
            await refreshApps()
            statusMessage = nil
        }
        return ok
    }

    func togglePin(_ package: String) {
        var pins = settings.pinnedApps
        if let i = pins.firstIndex(of: package) { pins.remove(at: i) } else { pins.append(package) }
        settings.pinnedApps = pins
    }

    // MARK: Errors

    /// Runs a TV action and turns any failure into the banner. Success
    /// doesn't clear the banner: a background refresh mustn't hide an error
    /// the user hasn't read.
    private func run(_ action: () async throws -> Void) async {
        do {
            try await action()
        } catch {
            report(error)
        }
    }

    func report(_ error: Error) {
        statusMessage = Self.message(for: error)
        switch error {
        case ADBError.unreachable, ADBError.timedOut: pairing = .unreachable("")
        case ADBError.adbNotFound: pairing = .adbMissing
        default: return
        }
        keyQueue = nil
        updateMediaKeys()
    }

    func reconnect() async {
        guard let current else { return }
        statusMessage = nil
        await connect(current.address)
    }

    static func message(for error: Error) -> String {
        switch error {
        case let e as ADBError: e.userMessage
        case let e as HomeSetupError: e.userMessage
        case TextEscapeError.unsupported(let c): "Can't type “\(c)” on the TV."
        case is LaunchBlocked: "The TV is asking for something. Use the remote or the live view."
        case is NotLaunchable: "This app can't be opened directly."
        case GateError.wrongApp: "Stopped: a different app came to the front."
        default: error.localizedDescription
        }
    }

    struct LaunchBlocked: Error {}
    struct NotLaunchable: Error {}
}
