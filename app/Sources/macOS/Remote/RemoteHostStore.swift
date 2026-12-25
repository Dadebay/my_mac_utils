import Foundation
import Observation

@Observable
@MainActor
final class RemoteHostStore {
    static let shared = RemoteHostStore()

    private(set) var hosts: [RemoteHost] = []
    private(set) var snippets: [RemoteSnippet] = []
    private(set) var loadError: String?

    static var directory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GlassDo/Remote", isDirectory: true)
    }

    static var knownHostsURL: URL { directory.appendingPathComponent("known_hosts") }
    static var pendingImportURL: URL { directory.appendingPathComponent("pending-import.json") }
    private var fileURL: URL { Self.directory.appendingPathComponent("vault.json") }

    private init() { reload() }

    func reload() {
        do { try importPendingIfPresent() }
        catch {
            loadError = "Termius aktarımı tamamlanamadı: \(error.localizedDescription)"
            return
        }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
        do {
            let snapshot = try JSONDecoder().decode(RemoteVaultSnapshot.self, from: Data(contentsOf: fileURL))
            guard snapshot.version == 1 else {
                loadError = "Sunucu verisinin sürümü desteklenmiyor."
                return
            }
            hosts = snapshot.hosts
            snippets = snapshot.snippets
            loadError = nil
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func importPendingIfPresent() throws {
        guard FileManager.default.fileExists(atPath: Self.pendingImportURL.path) else { return }
        let pending = try JSONDecoder().decode(PendingRemoteImport.self, from: Data(contentsOf: Self.pendingImportURL))
        guard pending.snapshot.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        for (id, password) in pending.passwords where !password.isEmpty {
            try RemoteCredentialStore.setPassword(password, for: id)
        }
        for (id, privateKey) in pending.privateKeys where !privateKey.isEmpty {
            try RemoteCredentialStore.setPrivateKey(privateKey, for: id)
        }
        for (id, passphrase) in pending.keyPassphrases where !passphrase.isEmpty {
            try RemoteCredentialStore.setKeyPassphrase(passphrase, for: id)
        }
        if let archive = pending.legacyArchive {
            try RemoteLegacyArchiveStore.save(archive)
        }

        let existing: RemoteVaultSnapshot
        if FileManager.default.fileExists(atPath: fileURL.path) {
            existing = try JSONDecoder().decode(RemoteVaultSnapshot.self, from: Data(contentsOf: fileURL))
        } else {
            existing = RemoteVaultSnapshot()
        }
        let importedIDs = Set(pending.snapshot.hosts.map(\.id))
        let importedSnippetIDs = Set(pending.snapshot.snippets.map(\.id))
        let mergedHosts = existing.hosts.filter { !importedIDs.contains($0.id) } + pending.snapshot.hosts
        let mergedSnippets = existing.snippets.filter { !importedSnippetIDs.contains($0.id) } + pending.snapshot.snippets
        try persist(hosts: mergedHosts, snippets: mergedSnippets)
        try FileManager.default.removeItem(at: Self.pendingImportURL)
    }

    func upsert(_ host: RemoteHost, password: String? = nil) throws {
        _ = try RemoteConnectionCommand.arguments(for: host, knownHosts: Self.knownHostsURL)
        if let password, !password.isEmpty {
            try RemoteCredentialStore.setPassword(password, for: host.id)
        }
        var updated = hosts
        if let index = updated.firstIndex(where: { $0.id == host.id }) {
            updated[index] = host
        } else {
            updated.append(host)
        }
        try persist(hosts: updated, snippets: snippets)
        hosts = updated
    }

    func remove(_ id: String) throws {
        let updated = hosts.filter { $0.id != id }
        try persist(hosts: updated, snippets: snippets)
        hosts = updated
        try RemoteCredentialStore.deletePassword(for: id)
    }

    func upsert(_ snippet: RemoteSnippet) throws {
        var updated = snippets
        if let index = updated.firstIndex(where: { $0.id == snippet.id }) {
            updated[index] = snippet
        } else {
            updated.append(snippet)
        }
        try persist(hosts: hosts, snippets: updated)
        snippets = updated
    }

    func removeSnippet(_ id: String) throws {
        let updated = snippets.filter { $0.id != id }
        try persist(hosts: hosts, snippets: updated)
        snippets = updated
    }

    private func persist(hosts: [RemoteHost], snippets: [RemoteSnippet]) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: Self.directory.path)
        let data = try JSONEncoder().encode(RemoteVaultSnapshot(hosts: hosts, snippets: snippets))
        try data.write(to: fileURL, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
