public enum GateError: Error, Equatable, Sendable {
    case wrongApp(expected: String, actual: ForegroundActivity?)
}

/// The only way automated key presses reach the TV. Checks the app in front
/// before every key, so a PIN prompt that pops up mid-sequence stops it.
public struct AutomationGate: Sendable {
    let client: ADBClient
    let address: DeviceAddress
    let remote: RemoteController

    public init(client: ADBClient, address: DeviceAddress, remote: RemoteController) {
        self.client = client
        self.address = address
        self.remote = remote
    }

    public func pressAutomated(_ keys: [RemoteKey], requiring package: String) async throws {
        for key in keys {
            let front = try await ForegroundApp.current(client: client, address: address)
            guard front?.package == package else {
                throw GateError.wrongApp(expected: package, actual: front)
            }
            try await remote.press(key)
        }
    }
}
