import Foundation
import Security

enum Keychain {
    static let service = "be.ohno.kore"
    static let account = "anthropic-api-key"

    private static func query() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func save(_ key: String) -> Bool {
        let data = Data(key.utf8)
        var q = query()
        if SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess {
            return SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess
        }
        q[kSecValueData as String] = data
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    static func load() -> String? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Whether a key is there, without reading it, so asking raises no keychain prompt.
    static func hasKey() -> Bool {
        SecItemCopyMatching(query() as CFDictionary, nil) == errSecSuccess
            || ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"]?.isEmpty == false
    }

    /// Keychain first; ANTHROPIC_API_KEY is a development fallback.
    static func apiKey() -> String? {
        if let k = load(), !k.isEmpty { return k }
        if let k = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !k.isEmpty { return k }
        return nil
    }
}
