import Foundation
import Security

extension ADBKeys {
    /// This device's key from the Keychain. If the Keychain refuses, a key
    /// for this run only: the TV will ask to Allow again next launch, but
    /// Ember still works.
    public static func forThisDevice() -> ADBKeys {
        if let k = try? loadOrCreate() { return k }
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048]
        return ADBKeys(privateKey: SecKeyCreateRandomKey(attrs as CFDictionary, nil)!)
    }
}
