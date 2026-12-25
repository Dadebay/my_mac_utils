import Foundation
import Security

/// Parolalar `vault.json` içine veya komut satırı argümanlarına yazılmaz.
enum RemoteCredentialStore {
    static let service = "com.dadebay.GlassDo.remote.password"
    private static let keyService = "com.dadebay.GlassDo.remote.private-key"
    private static let keyPassphraseService = "com.dadebay.GlassDo.remote.key-passphrase"

    static func password(for hostID: String) throws -> String? {
        try read(account: hostID, service: service)
    }

    static func read(account: String, service: String) throws -> String? {
        var query = baseQuery(account, service: service)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
              let password = String(data: data, encoding: .utf8)
        else { throw keychainError(status) }
        return password
    }

    static func setPassword(_ password: String, for hostID: String) throws {
        try set(password, account: hostID, service: service)
    }

    static func privateKey(for keyID: String) throws -> String? {
        try read(account: keyID, service: keyService)
    }

    static func setPrivateKey(_ privateKey: String, for keyID: String) throws {
        try set(privateKey, account: keyID, service: keyService)
    }

    static func keyPassphrase(for keyID: String) throws -> String? {
        try read(account: keyID, service: keyPassphraseService)
    }

    static func setKeyPassphrase(_ passphrase: String, for keyID: String) throws {
        try set(passphrase, account: keyID, service: keyPassphraseService)
    }

    static func set(_ value: String, account: String, service: String) throws {
        let data = Data(value.utf8)
        let query = baseQuery(account, service: service)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
            let added = SecItemAdd(insert as CFDictionary, nil)
            guard added == errSecSuccess else { throw keychainError(added) }
        } else if status != errSecSuccess {
            throw keychainError(status)
        }
    }

    static func deletePassword(for hostID: String) throws {
        let status = SecItemDelete(baseQuery(hostID) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw keychainError(status) }
    }

    private static func baseQuery(_ hostID: String) -> [String: Any] {
        baseQuery(hostID, service: service)
    }

    private static func baseQuery(_ account: String, service: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func keychainError(_ status: OSStatus) -> NSError {
        NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [
            NSLocalizedDescriptionKey: SecCopyErrorMessageString(status, nil) as String? ?? "Keychain hatası: \(status)"
        ])
    }
}
