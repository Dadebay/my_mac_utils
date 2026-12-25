import Foundation

struct RemoteForward: Codable, Hashable, Identifiable {
    enum Kind: String, Codable, CaseIterable { case local, remote, dynamic }

    var id: String = UUID().uuidString
    var kind: Kind
    var bindAddress: String = ""
    var localPort: Int
    var targetHost: String = ""
    var targetPort: Int = 0
}

struct RemoteHost: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var label: String = ""
    var address: String = ""
    var port: Int = 22
    var username: String = ""
    var group: String = ""
    var tags: [String] = []
    var identityFile: String? = nil
    var identityKeyID: String? = nil
    var agentForward: Bool = false
    var forwards: [RemoteForward] = []

    var displayName: String { label.isEmpty ? address : label }
}

struct RemoteSnippet: Codable, Hashable, Identifiable {
    var id: String = UUID().uuidString
    var title: String
    var command: String
}

struct RemoteVaultSnapshot: Codable {
    var version: Int = 1
    var hosts: [RemoteHost] = []
    var snippets: [RemoteSnippet] = []
}

/// Tek seferlik aktarım dosyası. GlassDo bunu kendi sürecinde Keychain'e
/// kaydeder ve başarılı aktarımın hemen ardından dosyayı kaldırır.
struct PendingRemoteImport: Codable {
    var snapshot: RemoteVaultSnapshot
    var passwords: [String: String]
    var privateKeys: [String: String]
    var keyPassphrases: [String: String]
    var legacyArchive: RemoteLegacyArchive?
}

struct RemoteHistoryEntry: Codable, Identifiable {
    var id: String
    var command: String
    var completedAt: String?
    var exitCode: Int?
}

struct RemoteLegacyArchive: Codable {
    var history: [RemoteHistoryEntry]
    /// Termius oturum günlüklerinin ham baytları; biçimleri sürüme göre
    /// değişebildiğinden kayıpsız saklanır.
    var sessionLogs: [String: Data]
}

enum RemoteConnectionError: LocalizedError {
    case invalidAddress
    case invalidPort
    case invalidUsername
    case invalidForward

    var errorDescription: String? {
        switch self {
        case .invalidAddress: "Sunucu adresi geçersiz."
        case .invalidPort: "Bağlantı noktası 1–65535 arasında olmalı."
        case .invalidUsername: "Kullanıcı adı geçersiz."
        case .invalidForward: "Port yönlendirme ayarı geçersiz."
        }
    }
}

/// OpenSSH seçenekleri ayrı argümanlar olarak verilir; kabuk komutu kurulmaz.
enum RemoteConnectionCommand {
    static func arguments(for host: RemoteHost, sftp: Bool = false, knownHosts: URL?) throws -> [String] {
        let address = host.address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty, !address.hasPrefix("-"), !address.contains("@"),
              !address.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains($0) })
        else { throw RemoteConnectionError.invalidAddress }
        guard (1...65535).contains(host.port) else { throw RemoteConnectionError.invalidPort }
        guard !host.username.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.union(.controlCharacters).contains($0) }),
              !host.username.hasPrefix("-")
        else { throw RemoteConnectionError.invalidUsername }

        var args: [String] = []
        if let knownHosts, FileManager.default.fileExists(atPath: knownHosts.path) {
            args += ["-o", "UserKnownHostsFile=\(knownHosts.path)"]
        }
        if let identity = host.identityFile, !identity.isEmpty {
            args += ["-i", identity, "-o", "IdentitiesOnly=yes"]
        }
        // `sftp` does not support ssh's `-l` option. Both tools accept
        // `-o User=...`, so the same safe argument path serves each one.
        if !host.username.isEmpty { args += ["-o", "User=\(host.username)"] }
        if sftp {
            args += ["-P", String(host.port)]
        } else {
            args += ["-p", String(host.port)]
            if host.agentForward { args.append("-A") }
            for forward in host.forwards {
                guard (1...65535).contains(forward.localPort) else { throw RemoteConnectionError.invalidForward }
                let bind = forward.bindAddress.isEmpty ? "" : "\(forward.bindAddress):"
                switch forward.kind {
                case .local, .remote:
                    guard !forward.targetHost.isEmpty, (1...65535).contains(forward.targetPort),
                          !forward.targetHost.contains(where: { $0.isWhitespace || $0.isNewline })
                    else { throw RemoteConnectionError.invalidForward }
                    args += [forward.kind == .local ? "-L" : "-R", "\(bind)\(forward.localPort):\(forward.targetHost):\(forward.targetPort)"]
                case .dynamic:
                    args += ["-D", "\(bind)\(forward.localPort)"]
                }
            }
        }
        args += ["--", address]
        return args
    }
}
