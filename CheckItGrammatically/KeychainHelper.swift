import Foundation
import Security

enum KeychainHelper {
    private static func query(_ provider: Provider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.cangogs.check-it-grammatically.apikeys",
         kSecAttrAccount as String: "apikey_\(provider.rawValue)"]
    }

    static func save(_ value: String, for provider: Provider) throws {
        let match = query(provider)
        let changes = [kSecValueData as String: Data(value.utf8)]
        var status = SecItemUpdate(match as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(match.merging(changes) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw APIError.keychain }
    }

    static func read(_ provider: Provider) throws -> String {
        var match = query(provider)
        match[kSecReturnData as String] = true
        match[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(match as CFDictionary, &result)
        if status == errSecItemNotFound { throw APIError.missingKey }
        guard status == errSecSuccess, let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else { throw APIError.keychain }
        return value
    }

    static func delete(_ provider: Provider) throws {
        let status = SecItemDelete(query(provider) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw APIError.keychain }
    }
}
