import Foundation

/// How the watch reaches the TV: through the paired iPhone (the default, no
/// setup), or through an Ember Relay the owner paired under Settings › Advanced.
public enum WatchMode: Equatable, Sendable {
    case phone
    case relay(RelayCredentials)

    public static func resolve(credentials: RelayCredentials?) -> WatchMode {
        credentials.map { .relay($0) } ?? .phone
    }
}

/// The calls for a mode. `phone` is how this watch reaches its iPhone.
public func calls(for mode: WatchMode, phone: BridgeTransport) -> RelayCalls {
    switch mode {
    case .phone: PhoneCalls(transport: phone)
    case .relay(let c): RelayClient(credentials: c)
    }
}
