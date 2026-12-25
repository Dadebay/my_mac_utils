import AppKit
import Darwin
import Observation
import SwiftTerm
import SwiftUI

@MainActor
final class RemoteSession: Identifiable {
    enum Kind { case ssh, sftp }

    let id = UUID()
    let host: RemoteHost
    let kind: Kind
    let terminal = LocalProcessTerminalView(frame: .zero)
    private let temporaryKeyURL: URL?

    init(host: RemoteHost, kind: Kind) throws {
        self.host = host
        self.kind = kind
        var connectionHost = host
        if let keyID = host.identityKeyID,
           let privateKey = try RemoteCredentialStore.privateKey(for: keyID) {
            let url = try RemoteTemporaryKey.write(privateKey)
            temporaryKeyURL = url
            connectionHost.identityFile = url.path
        } else {
            temporaryKeyURL = nil
        }
        let args: [String]
        do {
            args = try RemoteConnectionCommand.arguments(
                for: connectionHost, sftp: kind == .sftp, knownHosts: RemoteHostStore.knownHostsURL
            )
        } catch {
            if let temporaryKeyURL { try? FileManager.default.removeItem(at: temporaryKeyURL) }
            throw error
        }
        terminal.startProcess(executable: kind == .sftp ? "/usr/bin/sftp" : "/usr/bin/ssh", args: args)
    }

    var title: String { "\(host.displayName) · \(kind == .sftp ? "SFTP" : "SSH")" }

    func close() {
        terminal.terminate()
        if let temporaryKeyURL { try? FileManager.default.removeItem(at: temporaryKeyURL) }
    }
}

private enum RemoteTemporaryKey {
    private static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("GlassDo-SSH-Keys", isDirectory: true)
    }

    static func clearStaleFiles() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for file in files where file.pathExtension == "key" {
            try? FileManager.default.removeItem(at: file)
        }
    }

    static func write(_ privateKey: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        let url = directory.appendingPathComponent(UUID().uuidString + ".key")
        let descriptor = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let data = Data((privateKey.hasSuffix("\n") ? privateKey : privateKey + "\n").utf8)
        var failure: Int?
        data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(descriptor, base.advanced(by: offset), buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    failure = Int(errno)
                    break
                }
                if written == 0 {
                    failure = Int(EIO)
                    break
                }
                offset += written
            }
        }
        _ = Darwin.close(descriptor)
        if let failure {
            try? FileManager.default.removeItem(at: url)
            throw NSError(domain: NSPOSIXErrorDomain, code: failure)
        }
        return url
    }
}

@Observable
@MainActor
final class RemoteSessions {
    static let shared = RemoteSessions()

    private(set) var sessions: [RemoteSession] = []
    var selectedID: UUID?

    private init() { RemoteTemporaryKey.clearStaleFiles() }

    var selected: RemoteSession? { sessions.first { $0.id == selectedID } }

    func open(_ host: RemoteHost, kind: RemoteSession.Kind) throws {
        let session = try RemoteSession(host: host, kind: kind)
        sessions.append(session)
        selectedID = session.id
    }

    func close(_ id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        let session = sessions.remove(at: index)
        session.close()
        if selectedID == id { selectedID = sessions.last?.id }
    }

    func closeAll() {
        for session in sessions { session.close() }
        sessions.removeAll()
        selectedID = nil
    }
}

@MainActor
struct RemoteTerminalSurface: NSViewRepresentable {
    let session: RemoteSession

    func makeNSView(context: Context) -> LocalProcessTerminalView { session.terminal }
    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {}
}
