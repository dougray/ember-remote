import CryptoKit
import Foundation

/// The pairing math, byte for byte the same as the relay's Pairing.java.
public enum PairingCrypto {
    /// The watch's opening move: proves it knows the code, for the certificate it saw.
    public static func request(code: String, nonce: String, fingerprint: String) -> String {
        hmac(code, "ember-pair-req-v1\n\(nonce)\n\(fingerprint)")
    }

    public static func mac(code: String, nonce: String, fingerprint: String, token: String) -> String {
        hmac(code, "ember-pair-v1\n\(nonce)\n\(fingerprint)\n\(token)")
    }

    public static func proof(code: String, token: String) -> String {
        hmac(code, "ember-confirm-v1\n\(token)")
    }

    /// 16 random bytes as lowercase hex.
    public static func newNonce() -> String {
        hex(SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) })
    }

    static func hex<D: Sequence>(_ bytes: D) -> String where D.Element == UInt8 {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func hmac(_ key: String, _ message: String) -> String {
        hex(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: Data(key.utf8))))
    }
}
