import Foundation
import Security

/// Keeps an API key in the Mac's Keychain instead of a settings file.
public struct KeychainStore: Sendable {
    private let service: String
    private let account: String

    public init(service: String = "com.heeric2007.proxy", account: String = "anthropic-api-key") {
        self.service = service
        self.account = account
    }

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func read() -> String? {
        var result: CFTypeRef?
        let lookup = query.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(lookup as CFDictionary, &result) == errSecSuccess, let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saving an empty value removes the key.
    @discardableResult
    public func save(_ value: String) -> Bool {
        SecItemDelete(query as CFDictionary)
        guard !value.isEmpty else { return true }
        let item = query.merging([kSecValueData as String: Data(value.utf8)]) { $1 }
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
