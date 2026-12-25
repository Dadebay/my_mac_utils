import CryptoKit
import Foundation
import GlassDoKit

struct GmailAccount: Codable, Equatable, Identifiable, Sendable {
    let email: String
    let refreshToken: String
    var id: String { email }
}

struct GmailMessage: Equatable, Identifiable, Sendable {
    let account: String
    let messageID: String
    let threadID: String
    let sender: String
    let subject: String
    let snippet: String
    let date: Date
    var isUnread: Bool

    /// Aynı mesaj kimliği iki hesapta da görülebilir.
    var id: String { "\(account)/\(messageID)" }

    var webURL: URL {
        var components = URLComponents(string: "https://mail.google.com/mail/")!
        components.queryItems = [URLQueryItem(name: "authuser", value: account)]
        components.fragment = "all/\(threadID)"
        return components.url!
    }
}

enum GmailFilter: CaseIterable, Sendable {
    case all, unread, read

    func includes(_ message: GmailMessage) -> Bool {
        switch self {
        case .all: true
        case .unread: message.isUnread
        case .read: !message.isUnread
        }
    }
}

struct GmailInbox: Equatable, Sendable {
    var messages: [GmailMessage]
    /// Gelen kutusunun gerçek sayısı; yüklenmeyen mailler de dahil.
    var unreadCount: Int

    var hasUnloadedUnread: Bool { unreadCount > messages.count { $0.isUnread } }

    mutating func markRead(_ messageIDs: Set<String>) {
        for index in messages.indices where messages[index].isUnread && messageIDs.contains(messages[index].messageID) {
            messages[index].isUnread = false
            unreadCount = max(0, unreadCount - 1)
        }
    }
}

enum GmailError: LocalizedError, Equatable {
    case invalidClientID
    case signInFailed(String)
    case missingPermission
    case reconnectNeeded
    case server(status: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .invalidClientID:
            L10n.s("Google girişi bu sürümde henüz ayarlanmamış.", "Google sign-in isn't set up in this version yet.", "Вход через Google в этой версии ещё не настроен.")
        case .signInFailed(let reason):
            L10n.s("Google girişi tamamlanamadı: \(reason)", "Google sign-in failed: \(reason)", "Не удалось войти в Google: \(reason)")
        case .missingPermission:
            L10n.s("Gmail izni eksik. Hesabı yeniden bağla ve izin kutusunu işaretle.",
                   "Gmail permission is missing. Connect the account again and tick the permission box.",
                   "Нет разрешения Gmail. Подключите аккаунт снова и отметьте разрешение.")
        case .reconnectNeeded:
            L10n.s("Oturum sona erdi. Hesabı yeniden bağla.", "Session expired. Connect the account again.", "Сеанс истёк. Подключите аккаунт снова.")
        case .server(let status, let message):
            message.isEmpty ? "Google: HTTP \(status)" : message
        }
    }
}

/// iOS türü istemci: gizli anahtar gerektirmiyor, dönüş adresi istemci
/// kimliğinin ters çevrilmiş hâli; güvenliği PKCE sağlıyor.
struct GmailOAuth: Sendable {
    /// Okundu işaretlemeye izin veren en dar kapsam; `readonly` yetmiyor.
    static let scope = "https://www.googleapis.com/auth/gmail.modify"
    private static let suffix = ".apps.googleusercontent.com"

    let clientID: String
    let callbackScheme: String
    var redirectURI: String { "\(callbackScheme):/oauth2redirect" }

    init?(clientID rawValue: String) {
        let clientID = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clientID.hasSuffix(Self.suffix) else { return nil }
        let name = clientID.dropLast(Self.suffix.count)
        guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else { return nil }
        self.clientID = clientID
        callbackScheme = "com.googleusercontent.apps.\(name)"
    }

    static func randomToken() -> String {
        base64URL(Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    func authorizationURL(verifier: String, state: String) -> URL {
        var components = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scope),
            URLQueryItem(name: "code_challenge", value: Self.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "prompt", value: "select_account consent"),
        ]
        return components.url!
    }

    static func code(from callback: URL, state: String) throws -> String {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw GmailError.signInFailed("state") }
        if let error = value("error") { throw GmailError.signInFailed(error) }
        guard let code = value("code"), !code.isEmpty else { throw GmailError.signInFailed("code") }
        return code
    }

    static func formBody(_ fields: [String: String]) -> Data {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return Data(fields.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").utf8)
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Gmail yanıtları

struct GmailMessageResponse: Decodable {
    struct Payload: Decodable { let headers: [Header]? }
    struct Header: Decodable { let name: String; let value: String }

    let id: String
    let threadId: String
    let labelIds: [String]?
    let snippet: String?
    let internalDate: String?
    let payload: Payload?

    func message(account: String) -> GmailMessage {
        func header(_ name: String) -> String {
            payload?.headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value ?? ""
        }
        return GmailMessage(
            account: account,
            messageID: id,
            threadID: threadId,
            sender: Self.displayName(header("From")),
            subject: header("Subject"),
            snippet: Self.unescape(snippet ?? ""),
            date: Date(timeIntervalSince1970: (Double(internalDate ?? "") ?? 0) / 1000),
            isUnread: labelIds?.contains("UNREAD") ?? false
        )
    }

    /// `"Ad Soyad" <ad@site.com>` → `Ad Soyad`; ad yoksa adres.
    static func displayName(_ from: String) -> String {
        guard let bracket = from.lastIndex(of: "<") else { return from }
        let name = from[..<bracket].trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
        return name.isEmpty ? from[bracket...].trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) : name
    }

    /// Gmail özet metnini HTML kaçışlı veriyor. `&amp;` en sonda: yoksa
    /// `&amp;lt;` iki kez çözülürdü.
    static func unescape(_ text: String) -> String {
        [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }
}
