/// Sends remote buttons and text to one TV. These are manual actions: the
/// user is looking at the TV, so no foreground check is made. Automated
/// sequences go through `AutomationGate`.
public struct RemoteController: Sendable {
    static let textChunk = 100

    let client: ADBClient
    let address: DeviceAddress

    public init(client: ADBClient, address: DeviceAddress) {
        self.client = client
        self.address = address
    }

    /// Fastest first: a write into an open stream to the TV's virtual
    /// keyboard; then `sendevent` (about 0.3 s); then `input keyevent`,
    /// which starts a Java process per press (over 1 s on a Fire TV
    /// Edition TV).
    public func press(_ k: RemoteKey) async throws {
        if let stream = await client.keyStream(address) {
            do {
                try stream.pipe.write(InputEvent.press(code: k.linuxCode, size: stream.eventSize))
                return
            } catch {
                await client.dropKeyStream(address)
            }
        }
        if let dev = await client.keyInputDevice(address) {
            let c = k.linuxCode
            do {
                _ = try await client.shell(address,
                    "sendevent \(dev) 1 \(c) 1; sendevent \(dev) 0 0 0; sendevent \(dev) 1 \(c) 0; sendevent \(dev) 0 0 0")
                return
            } catch ADBError.failed {
                await client.disableFastKeys(address)
            }
        }
        _ = try await client.shell(address, "input keyevent \(k.keycode)")
    }

    /// Toggles the TV's power, the same as the remote's power button.
    public func power() async throws {
        _ = try await client.shell(address, "input keyevent 26")
    }

    /// Types into whatever field has focus on the TV. Validates the whole
    /// string before sending any of it.
    public func type(_ text: String) async throws {
        let chars = Array(text)
        let chunks = stride(from: 0, to: chars.count, by: Self.textChunk).map {
            String(chars[$0..<min($0 + Self.textChunk, chars.count)])
        }
        let escaped = try chunks.map(TextEscaper.escape)
        for chunk in escaped {
            _ = try await client.shell(address, "input text \(chunk)")
        }
    }

    /// Force-stops the app in front and returns its package. Never stops the
    /// home screen.
    @discardableResult
    public func forceStopForegroundApp() async throws -> String? {
        guard let front = try await ForegroundApp.current(client: client, address: address),
              !ForegroundApp.homePackages.contains(front.package) else { return nil }
        _ = try await client.shell(address, "am force-stop \(front.package)")
        return front.package
    }

    /// Force-stops the app in front and opens it again through the safe
    /// launcher. Nil if nothing was stopped.
    @discardableResult
    public func relaunchForegroundApp() async throws -> LaunchOutcome? {
        guard let package = try await forceStopForegroundApp() else { return nil }
        return try await SafeLauncher(client: client, address: address,
                                      catalog: AppCatalog(client: client, address: address)).launch(package)
    }
}
