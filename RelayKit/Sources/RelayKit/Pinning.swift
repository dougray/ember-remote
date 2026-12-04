import CryptoKit
import Foundation

/// Trusts exactly one certificate: the relay's, by SHA-256 fingerprint. With
/// no expected fingerprint (pairing), it accepts the certificate and records
/// what it saw, so pairing can check it against the HMAC-bound fingerprint.
public final class PinningDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let expected: String?
    private let lock = NSLock()
    private var _seen: String?

    public init(expected: String?) {
        self.expected = expected
    }

    /// The fingerprint of the last certificate the relay presented.
    public var seen: String? {
        get { lock.withLock { _seen } }
        set { lock.withLock { _seen = newValue } }
    }

    public func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                           completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        let fp = Self.fingerprint(of: leaf)
        seen = fp
        if let expected, expected != fp {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    static func fingerprint(of cert: SecCertificate) -> String {
        PairingCrypto.hex(SHA256.hash(data: SecCertificateCopyData(cert) as Data))
    }
}
