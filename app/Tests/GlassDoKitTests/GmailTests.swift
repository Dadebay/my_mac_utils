import Foundation
import Testing

struct GmailTests {
    @Test("İstemci kimliği doğrulanır ve dönüş şemasına çevrilir")
    func clientID() throws {
        let oauth = try #require(GmailOAuth(clientID: " 123-abc.apps.googleusercontent.com\n"))
        #expect(oauth.clientID == "123-abc.apps.googleusercontent.com")
        #expect(oauth.redirectURI == "com.googleusercontent.apps.123-abc:/oauth2redirect")
        for invalid in ["", "123", ".apps.googleusercontent.com", "a/b.apps.googleusercontent.com"] {
            #expect(GmailOAuth(clientID: invalid) == nil, "\(invalid)")
        }
    }

    @Test("PKCE özeti RFC 7636 örneğiyle aynı")
    func pkce() {
        #expect(GmailOAuth.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")
            == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        #expect(GmailOAuth.randomToken().count == 43)
    }

    @Test("Geri dönüş yalnızca doğru state ile kabul edilir")
    func callback() throws {
        func url(_ query: String) -> URL { URL(string: "com.example:/oauth2redirect?\(query)")! }
        #expect(try GmailOAuth.code(from: url("state=s&code=4%2F0A"), state: "s") == "4/0A")
        #expect(throws: GmailError.signInFailed("state")) { try GmailOAuth.code(from: url("state=x&code=c"), state: "s") }
        #expect(throws: GmailError.signInFailed("access_denied")) {
            try GmailOAuth.code(from: url("state=s&error=access_denied"), state: "s")
        }
    }

    @Test("Form gövdesi özel karakterleri kodlar")
    func form() {
        #expect(String(decoding: GmailOAuth.formBody(["code": "4/a+b&c"]), as: UTF8.self) == "code=4%2Fa%2Bb%26c")
    }

    @Test("Gmail yanıtı satıra çevrilir")
    func message() throws {
        let json = #"""
        {"id":"m1","threadId":"t1","labelIds":["INBOX","UNREAD"],"snippet":"Tom &amp; Jerry&#39;s &amp;lt;","internalDate":"1700000000000",
         "payload":{"headers":[{"name":"from","value":"\"Ada, Can\" <ada@x.com>"},{"name":"Subject","value":"Selam"}]}}
        """#
        let message = try JSONDecoder().decode(GmailMessageResponse.self, from: Data(json.utf8)).message(account: "me@gmail.com")
        #expect(message.sender == "Ada, Can")
        #expect(message.subject == "Selam")
        #expect(message.snippet == "Tom & Jerry's &lt;")
        #expect(message.date == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(message.isUnread)
        #expect(message.webURL.absoluteString == "https://mail.google.com/mail/?authuser=me@gmail.com#all/t1")
        #expect(GmailMessageResponse.displayName("<a@x.com>") == "a@x.com")
        #expect(GmailMessageResponse.displayName("a@x.com") == "a@x.com")
    }

    @Test("Okundu işareti yalnızca seçilen okunmamışları değiştirir")
    func markRead() {
        func message(_ id: String, unread: Bool) -> GmailMessage {
            GmailMessage(account: "a", messageID: id, threadID: id, sender: "", subject: "", snippet: "", date: .now, isUnread: unread)
        }
        var inbox = GmailInbox(messages: [message("1", unread: true), message("2", unread: true), message("3", unread: false)], unreadCount: 2)
        #expect(!inbox.hasUnloadedUnread)
        inbox.markRead(["1", "3", "yok"])
        #expect(inbox.unreadCount == 1)
        #expect(inbox.messages.filter(GmailFilter.unread.includes).map(\.messageID) == ["2"])
        #expect(inbox.messages.filter(GmailFilter.read.includes).map(\.messageID) == ["1", "3"])
        inbox.unreadCount = 5
        #expect(inbox.hasUnloadedUnread)
    }
}
