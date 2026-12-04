import Foundation
import Security

/// One generic-password Keychain item, readable only on this device.
struct KeychainItem: Sendable {
    let service: String
    let account: String

    func read() -> Data? {
        var out: CFTypeRef?
        let status = SecItemCopyMatching(base.merging([
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]) { $1 } as CFDictionary, &out)
        return status == errSecSuccess ? out as? Data : nil
    }

    func write(_ data: Data?) throws {
        SecItemDelete(base as CFDictionary)
        guard let data else { return }
        let status = SecItemAdd(base.merging([
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 } as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    private var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

public struct KeychainError: Error, Equatable {
    public let status: OSStatus
}
