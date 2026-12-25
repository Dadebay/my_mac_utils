import CryptoKit
import Foundation
import Security

/// Eski komut geçmişi gizli komutlar içerebilir; düz JSON olarak tutulmaz.
@MainActor
enum RemoteLegacyArchiveStore {
    private static let service = "com.dadebay.GlassDo.remote.archive-key"
    private static let account = "local"
    private static var archiveURL: URL { RemoteHostStore.directory.appendingPathComponent("legacy-archive.aesgcm") }

    static func save(_ archive: RemoteLegacyArchive) throws {
        let key = try encryptionKey(createIfMissing: true)
        let cleartext = try JSONEncoder().encode(archive)
        let sealed = try AES.GCM.seal(cleartext, using: SymmetricKey(data: key))
        guard let combined = sealed.combined else { throw CocoaError(.fileWriteUnknown) }
        try combined.write(to: archiveURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archiveURL.path)
    }

    static func load() throws -> RemoteLegacyArchive? {
        guard FileManager.default.fileExists(atPath: archiveURL.path) else { return nil }
        let key = try encryptionKey(createIfMissing: false)
        let combined = try Data(contentsOf: archiveURL)
        let sealed = try AES.GCM.SealedBox(combined: combined)
        return try JSONDecoder().decode(
            RemoteLegacyArchive.self,
            from: AES.GCM.open(sealed, using: SymmetricKey(data: key))
        )
    }

    private static func encryptionKey(createIfMissing: Bool) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        var read = query
        read[kSecReturnData as String] = true
        read[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(read as CFDictionary, &result)
        if status == errSecSuccess, let data = result as? Data, data.count == 32 { return data }
        guard status == errSecItemNotFound, createIfMissing else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }

        var bytes = Data(count: 32)
        let randomStatus = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, 32, buffer.baseAddress!)
        }
        guard randomStatus == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(randomStatus))
        }
        var insert = query
        insert[kSecValueData as String] = bytes
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        let added = SecItemAdd(insert as CFDictionary, nil)
        guard added == errSecSuccess else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(added))
        }
        return bytes
    }
}
