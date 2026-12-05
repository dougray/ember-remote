import Foundation

public enum LaunchOutcome: Equatable, Sendable {
    case inFront
    /// Something else is in front, such as a PIN prompt. Nothing more was sent.
    case blocked(ForegroundActivity?)
    case notLaunchable
}

/// Opens apps by intent, never by key presses, then checks the app actually
/// came to the front.
public struct SafeLauncher: Sendable {
    let client: ADBClient
    let address: DeviceAddress
    let catalog: AppCatalog
    let settleTimeout: Double
    let pollEvery: Double

    public init(client: ADBClient, address: DeviceAddress, catalog: AppCatalog,
                settleTimeout: Double = 4, pollEvery: Double = 0.25) {
        self.client = client
        self.address = address
        self.catalog = catalog
        self.settleTimeout = settleTimeout
        self.pollEvery = pollEvery
    }

    public func launch(_ package: String) async throws -> LaunchOutcome {
        // Fire TV's settings package has no launcher screen: open Settings directly.
        if package == AppCatalog.settingsPackage {
            try await RemoteController(client: client, address: address).openSettings()
            return .inFront
        }
        guard let component = try await catalog.launchComponent(for: package) else { return .notLaunchable }
        _ = try await client.shell(address, "am start -n \(component)")
        let deadline = Date().addingTimeInterval(settleTimeout)
        var front: ForegroundActivity?
        repeat {
            front = try await ForegroundApp.current(client: client, address: address)
            if front?.package == package { return .inFront }
            try await Task.sleep(for: .seconds(pollEvery))
        } while Date() < deadline
        return .blocked(front)
    }
}
