import AppKit
import FirebaseCore
import Foundation
import Observation

@Observable
@MainActor
final class GmailStore {
    static let shared = GmailStore()

    private(set) var accounts: [GmailAccount] = []
    private(set) var inboxes: [String: GmailInbox] = [:]
    private(set) var errors: [String: String] = [:]
    private(set) var isRefreshing = false
    private(set) var isConnecting = false
    private(set) var isMarking = false

    /// Kimlik `GoogleService-Info.plist`'ten geliyor. Gizli değil: iOS türü
    /// istemcilerin gizli anahtarı yok.
    private let oauth = GmailOAuth(clientID: FirebaseApp.app()?.options.clientID ?? "")
    var unreadCount: Int { inboxes.values.reduce(0) { $0 + $1.unreadCount } }

    private var accessTokens: [String: (value: String, expires: Date)] = [:]
    private var lastRefresh = Date.distantPast

    private static let keychainService = "com.dadebay.GlassDo.gmail"

    private init() {}

    func messages(for account: String?, filter: GmailFilter) -> [GmailMessage] {
        inboxes.filter { account == nil || $0.key == account }
            .flatMap { $0.value.messages.filter(filter.includes) }
            .sorted { $0.date > $1.date }
    }

    /// Sayfa açılınca: hesapları oku, son yenileme eskiyse yenile.
    func open() async throws {
        if accounts.isEmpty { accounts = try Self.load() }
        if Date.now.timeIntervalSince(lastRefresh) > 60 { await refresh() }
    }

    func refresh() async {
        guard !isRefreshing, !isMarking, !accounts.isEmpty else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        await withTaskGroup(of: Void.self) { group in
            for account in accounts { group.addTask { await self.refresh(account) } }
        }
        lastRefresh = .now
    }

    func connect(authenticate: (URL, _ callbackScheme: String) async throws -> URL) async throws {
        guard !isConnecting else { return }
        guard let oauth else { throw GmailError.invalidClientID }
        isConnecting = true
        defer { isConnecting = false }

        let verifier = GmailOAuth.randomToken()
        let state = GmailOAuth.randomToken()
        let callback = try await authenticate(
            oauth.authorizationURL(verifier: verifier, state: state), oauth.callbackScheme
        )
        let tokens = try await GmailAPI.exchange(
            code: GmailOAuth.code(from: callback, state: state), verifier: verifier, oauth: oauth
        )
        guard let refreshToken = tokens.refresh_token else { throw GmailError.signInFailed("refresh_token") }
        let account = GmailAccount(
            email: try await GmailAPI.email(accessToken: tokens.access_token), refreshToken: refreshToken
        )

        // Anahtar Zinciri yeniden okunuyor: ilk okuma başarısız olduysa
        // boş listeyle kayıtlı hesapların üzerine yazılmasın.
        try save(Self.load().filter { $0.email != account.email } + [account])
        remember(tokens, for: account.email)
        await refresh(account)
    }

    func remove(_ account: GmailAccount) async throws {
        try save(Self.load().filter { $0.email != account.email })
        inboxes[account.email] = nil
        errors[account.email] = nil
        accessTokens[account.email] = nil
        // İnternet yoksa da hesap bu Mac'ten kalkmış oluyor.
        try? await GmailAPI.revoke(account.refreshToken)
    }

    /// Bir hesap hata verse de ötekiler işaretleniyor; hata sonda bildiriliyor.
    func markRead(_ messages: [GmailMessage]) async throws {
        // Süren bir yenileme eski okunmamış durumunu geri yazardı.
        guard !isMarking, !isRefreshing else { return }
        isMarking = true
        defer { isMarking = false }

        var failures: [String] = []
        for (email, group) in Dictionary(grouping: messages, by: \.account).sorted(by: { $0.key < $1.key }) {
            guard let account = accounts.first(where: { $0.email == email }) else { continue }
            let ids = group.map(\.messageID)
            do {
                try await GmailAPI.markRead(ids, accessToken: accessToken(for: account))
                inboxes[email]?.markRead(Set(ids))
                if inboxes[email]?.hasUnloadedUnread == true { await refresh(account) }
            } catch {
                if case GmailError.server(status: 401, _) = error { accessTokens[email] = nil }
                failures.append("\(email): \(error.localizedDescription)")
            }
        }
        if !failures.isEmpty { throw GmailError.server(status: 0, message: failures.joined(separator: "\n")) }
    }

    /// Hesaplar ayrı Chrome profillerinde olabiliyor; Chrome doğru profili
    /// adresten kendisi buluyor, bulamazsa son kullanılan profili açıyor.
    func openInBrowser(_ message: GmailMessage) {
        let url = message.webURL
        guard let browser = NSWorkspace.shared.urlForApplication(toOpen: url),
              Bundle(url: browser)?.bundleIdentifier == "com.google.Chrome"
        else {
            NSWorkspace.shared.open(url)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        // Chrome açıkken argümanlar ancak yeni süreçle iletiliyor; o süreç
        // isteği açık Chrome'a devredip kapanıyor.
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--profile-email=\(message.account)", url.absoluteString]
        NSWorkspace.shared.openApplication(at: browser, configuration: configuration)
    }

    private func refresh(_ account: GmailAccount) async {
        do {
            let inbox = try await GmailAPI.inbox(
                account: account.email, accessToken: accessToken(for: account),
                known: inboxes[account.email]?.messages ?? []
            )
            // Yenileme sürerken hesap kaldırılmış ya da yeniden bağlanmış olabilir.
            guard accounts.contains(account) else { return }
            inboxes[account.email] = inbox
            errors[account.email] = nil
        } catch {
            guard accounts.contains(account) else { return }
            if case GmailError.server(status: 401, _) = error { accessTokens[account.email] = nil }
            errors[account.email] = error.localizedDescription
        }
    }

    private func accessToken(for account: GmailAccount) async throws -> String {
        if let token = accessTokens[account.email], token.expires > .now { return token.value }
        guard let oauth else { throw GmailError.invalidClientID }
        let tokens = try await GmailAPI.refresh(account.refreshToken, oauth: oauth)
        if accounts.contains(account) { remember(tokens, for: account.email) }
        return tokens.access_token
    }

    private func remember(_ tokens: GmailAPI.Tokens, for email: String) {
        accessTokens[email] = (tokens.access_token, .now.addingTimeInterval(tokens.expires_in - 60))
    }

    // Bütün hesaplar tek kayıtta: hesap başına kayıt, imza değiştiğinde
    // her biri için ayrı Anahtar Zinciri izni sordururdu.
    private static func load() throws -> [GmailAccount] {
        guard let json = try RemoteCredentialStore.read(account: "accounts", service: keychainService) else { return [] }
        return try JSONDecoder().decode([GmailAccount].self, from: Data(json.utf8))
    }

    private func save(_ updated: [GmailAccount]) throws {
        let sorted = updated.sorted { $0.email < $1.email }
        let json = String(decoding: try JSONEncoder().encode(sorted), as: UTF8.self)
        try RemoteCredentialStore.set(json, account: "accounts", service: Self.keychainService)
        accounts = sorted
    }
}
