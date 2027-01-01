import Foundation
import Security

/// Bewaart sleutels en wachtwoorden in de sleutelhanger. Ze gaan mee als je rechtstreeks overzet naar een nieuwe iPhone.
enum Keychain {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "homehub",
         kSecAttrAccount as String: account]
    }

    static func read(_ account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Laat een bestaande sleutel meegaan naar een nieuwe iPhone, zonder hem te wissen of te wijzigen.
    @discardableResult static func allowMoving(_ account: String) -> Bool { SecItemUpdate(query(account) as CFDictionary, [kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked] as CFDictionary) == errSecSuccess }

    @discardableResult
    static func write(_ value: String?, account: String, whileLocked: Bool = false) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        guard let value, !value.isEmpty else { return true }
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = whileLocked ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}
