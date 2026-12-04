import Foundation

/// Everything that can go wrong talking to the relay, each with one plain line to show.
public enum RelayError: Error, Equatable, Sendable {
    case unreachableRelay
    case tvUnreachable(String)
    case unauthorized
    case forbidden
    case badCode
    case fingerprintMismatch
    case phoneUnreachable
    case noTV

    public var message: String {
        switch self {
        case .unreachableRelay: "Ember Relay isn't answering."
        case .tvUnreachable(let line): line
        case .unauthorized: "This watch isn't paired with Ember Relay. Pair it again."
        case .forbidden: "This watch can't do that."
        case .badCode: "That code didn't work. Check it and try again."
        case .fingerprintMismatch: "That isn't your Ember Relay. Check the address."
        case .phoneUnreachable: "Can't reach your iPhone."
        case .noTV: "Open Ember Remote on your iPhone and connect your TV."
        }
    }
}
