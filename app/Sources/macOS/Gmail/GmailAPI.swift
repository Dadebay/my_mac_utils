import Foundation

/// Google ile doğrudan konuşan katman; arada başka sunucu yok.
enum GmailAPI {
    struct Tokens: Decodable, Sendable {
        let access_token: String
        let expires_in: Double
        let refresh_token: String?
        let scope: String?
    }

    /// shortcut: hesap başına en yeni 100 okunmamış ve 25 okunmuş mail, daha eskisi gerekirse `nextPageToken` ile sayfala.
    private static let unreadLimit = 100
    private static let readLimit = 25
    private static let base = "https://gmail.googleapis.com/gmail/v1/users/me/"

    /// Mail bilgileri diskteki ortak önbelleğe yazılmasın.
    private static let session = URLSession(configuration: .ephemeral)

    static func exchange(code: String, verifier: String, oauth: GmailOAuth) async throws -> Tokens {
        let tokens = try await token([
            "client_id": oauth.clientID, "code": code, "code_verifier": verifier,
            "grant_type": "authorization_code", "redirect_uri": oauth.redirectURI,
        ])
        guard tokens.scope?.split(separator: " ").contains(Substring(GmailOAuth.scope)) == true
        else { throw GmailError.missingPermission }
        return tokens
    }

    static func refresh(_ refreshToken: String, oauth: GmailOAuth) async throws -> Tokens {
        try await token([
            "client_id": oauth.clientID, "refresh_token": refreshToken, "grant_type": "refresh_token",
        ])
    }

    static func revoke(_ refreshToken: String) async throws {
        _ = try await send(form("https://oauth2.googleapis.com/revoke", ["token": refreshToken]))
    }

    static func email(accessToken: String) async throws -> String {
        struct Profile: Decodable { let emailAddress: String }
        let profile: Profile = try await get("profile", accessToken: accessToken)
        return profile.emailAddress
    }

    /// `known`: önceki yenilemeden kalan mailler. Başlık ve özet değişmediği
    /// için yalnızca yeni gelenlerin ayrıntısı isteniyor.
    static func inbox(account: String, accessToken: String, known: [GmailMessage]) async throws -> GmailInbox {
        struct Label: Decodable { let messagesUnread: Int? }

        let label: Label = try await get("labels/INBOX", accessToken: accessToken)
        let unread = try await messageIDs("in:inbox is:unread", limit: unreadLimit, accessToken: accessToken)
        let read = try await messageIDs("in:inbox is:read", limit: readLimit, accessToken: accessToken)
        let unreadIDs = Set(unread)
        let wanted = unreadIDs.union(read)

        var messages = known.filter { wanted.contains($0.messageID) }
        let missing = Array(wanted.subtracting(messages.map(\.messageID)))
        // Beşerli: Gmail aynı hesap için çok sayıda eşzamanlı isteği 429 ile reddediyor.
        for start in stride(from: 0, to: missing.count, by: 5) {
            messages += try await withThrowingTaskGroup(of: GmailMessage?.self) { group in
                for id in missing[start..<min(start + 5, missing.count)] {
                    group.addTask { try await message(id, account: account, accessToken: accessToken) }
                }
                return try await group.reduce(into: []) { if let message = $1 { $0.append(message) } }
            }
        }
        for index in messages.indices { messages[index].isUnread = unreadIDs.contains(messages[index].messageID) }
        return GmailInbox(messages: messages, unreadCount: label.messagesUnread ?? 0)
    }

    static func markRead(_ messageIDs: [String], accessToken: String) async throws {
        struct Body: Encodable { let ids: [String]; let removeLabelIds = ["UNREAD"] }
        var request = URLRequest(url: URL(string: base + "messages/batchModify")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(ids: messageIDs))
        _ = try await send(request)
    }

    private static func messageIDs(_ search: String, limit: Int, accessToken: String) async throws -> [String] {
        struct List: Decodable { struct Item: Decodable { let id: String }; let messages: [Item]? }
        let list: List = try await get("messages", query: [
            URLQueryItem(name: "q", value: search),
            URLQueryItem(name: "maxResults", value: String(limit)),
        ], accessToken: accessToken)
        return (list.messages ?? []).map(\.id)
    }

    private static func message(_ id: String, account: String, accessToken: String) async throws -> GmailMessage? {
        do {
            let response: GmailMessageResponse = try await get("messages/\(id)", query: [
                URLQueryItem(name: "format", value: "metadata"),
                URLQueryItem(name: "metadataHeaders", value: "From"),
                URLQueryItem(name: "metadataHeaders", value: "Subject"),
            ], accessToken: accessToken)
            return response.message(account: account)
        } catch GmailError.server(status: 404, _) {
            return nil // Liste alındıktan sonra silinmiş.
        }
    }

    private static func get<Value: Decodable>(
        _ path: String, query: [URLQueryItem] = [], accessToken: String
    ) async throws -> Value {
        var components = URLComponents(string: base + path)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        return try JSONDecoder().decode(Value.self, from: try await send(request))
    }

    private static func token(_ fields: [String: String]) async throws -> Tokens {
        let data = try await send(form("https://oauth2.googleapis.com/token", fields))
        return try JSONDecoder().decode(Tokens.self, from: data)
    }

    private static func form(_ url: String, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = GmailOAuth.formBody(fields)
        return request
    }

    private static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw error(status: status, data: data) }
        return data
    }

    /// Token ucu hatayı düz metin, Gmail ucu nesne olarak veriyor.
    private static func error(status: Int, data: Data) -> GmailError {
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let code = json?["error"] as? String {
            return code == "invalid_grant"
                ? .reconnectNeeded
                : .server(status: status, message: json?["error_description"] as? String ?? code)
        }
        let detail = json?["error"] as? [String: Any]
        let message = detail?["message"] as? String ?? ""
        // Okuma izniyle bağlanmış eski hesaplar okundu işaretleyemiyor.
        if status == 403, message.contains("insufficient authentication scopes") { return .missingPermission }
        return .server(status: status, message: message)
    }
}
