import Foundation
import Security

/// Ember's own ADB key on this device. The TV asks once to Allow it.
/// Kept in the Keychain, this device only; it never leaves the phone.
public final class ADBKeys: @unchecked Sendable {   // SecKey is immutable and thread-safe
    /// Shown in the TV's list of allowed computers.
    static let keyName = "ember"

    let privateKey: SecKey
    let publicKey: SecKey

    init(privateKey: SecKey) {
        self.privateKey = privateKey
        self.publicKey = SecKeyCopyPublicKey(privateKey)!
    }

    public static func loadOrCreate(tag: String = "org.embertv.adbkey") throws -> ADBKeys {
        let tagData = Data(tag.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: tagData,
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecReturnRef as String: true,
        ]
        var found: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let key = found {
            return ADBKeys(privateKey: key as! SecKey)   // swiftlint:disable:this force_cast — CF type
        }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: tagData,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ],
        ]
        var err: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attrs as CFDictionary, &err) else {
            throw ADBError.failed("Couldn't make Ember's TV key: \(err?.takeRetainedValue().localizedDescription ?? "unknown")")
        }
        return ADBKeys(privateKey: key)
    }

    /// PKCS#1 v1.5 over the raw 20-byte token: adbd checks it with RSA_verify(NID_sha1, token).
    func sign(token: Data) throws -> Data {
        var err: Unmanaged<CFError>?
        guard let sig = SecKeyCreateSignature(privateKey, .rsaSignatureDigestPKCS1v15SHA1, token as CFData, &err) else {
            throw ADBError.failed("Couldn't sign the TV's request: \(err?.takeRetainedValue().localizedDescription ?? "unknown")")
        }
        return sig as Data
    }

    /// Android's RSAPublicKey struct, base64, then " name" and a NUL: the AUTH RSAPUBLICKEY payload.
    func androidPublicKey(name: String) -> Data {
        let n = (try? RSAMath.modulusWords(of: publicKey)) ?? []
        var raw = Data(capacity: 524)
        func put(_ w: UInt32) { withUnsafeBytes(of: w.littleEndian) { raw.append(contentsOf: $0) } }
        put(UInt32(n.count))
        put(RSAMath.n0inv(n.first ?? 1))
        n.forEach(put)
        RSAMath.rr(n).forEach(put)
        put(65537)
        return Data((raw.base64EncodedString() + " " + name + "\0").utf8)
    }
}
