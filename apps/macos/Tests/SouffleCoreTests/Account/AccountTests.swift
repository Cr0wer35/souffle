import Foundation
import SouffleCore
import Testing

@Suite("SignInLink")
struct SignInLinkTests {
    private let token = String(repeating: "a1", count: 32)

    @Test("The link of the e-mail page gives its token")
    func valid() {
        #expect(SignInLink(url: URL(string: "souffle://signin?token=\(token)")!)?.token == token)
        #expect(SignInLink(url: URL(string: "SOUFFLE://SignIn?token=\(token)")!)?.token == token)
    }

    @Test("Any other address is ignored", arguments: [
        "https://signin?token=TOKEN", "souffle://open?token=TOKEN", "souffle://signin", "souffle://signin?code=TOKEN",
        "souffle://signin?token=abc", "souffle://signin?token=TOKENff", "souffle://signin?token=TOKEN%20",
    ])
    func invalid(address: String) {
        let url = URL(string: address.replacingOccurrences(of: "TOKEN", with: token))!
        #expect(SignInLink(url: url) == nil)
    }

    @Test("A token with a non-hex character is ignored")
    func notHex() {
        let bad = String(token.dropLast()) + "g"
        #expect(SignInLink(url: URL(string: "souffle://signin?token=\(bad)")!) == nil)
    }
}

@Suite("SignInCode")
struct SignInCodeTests {
    @Test("The field keeps six digits, spaces and letters dropped")
    func digits() {
        #expect(SignInCode.digits("123 456") == "123456")
        #expect(SignInCode.digits("12a3-45 678") == "123456")
        #expect(SignInCode.digits("١٢٣") == "")
        #expect(SignInCode.isComplete("123 456"))
        #expect(!SignInCode.isComplete("12345"))
    }
}

@Suite("Account requests")
struct AccountRequestTests {
    private func json(_ data: Data) throws -> [String: String] {
        try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
    }

    @Test("The link request sends the trimmed e-mail and the device")
    func link() throws {
        let body = try json(SouffleAPIRequest.encode(SignInLinkRequest(email: " vous@exemple.fr\n", deviceName: "Mac de test")))
        #expect(body == ["email": "vous@exemple.fr", "device_name": "Mac de test"])
    }

    @Test("A session from the link sends the token, never an e-mail")
    func sessionFromLink() throws {
        let request = SessionRequest(proof: .link(token: "t"), deviceName: "Mac", appVersion: "0.1.0")
        #expect(try json(SouffleAPIRequest.encode(request)) == ["token": "t", "device_name": "Mac", "app_version": "0.1.0"])
    }

    @Test("A session from the code sends the request it answers and the code")
    func sessionFromCode() throws {
        let request = UUID()
        let body = SessionRequest(proof: .code(requestId: request, code: "123456"), deviceName: "Mac", appVersion: "0.1.0")
        #expect(try json(SouffleAPIRequest.encode(body))
            == ["request_id": request.uuidString, "code": "123456", "device_name": "Mac", "app_version": "0.1.0"])
    }

    @Test("The session answer of the server is read")
    func sessionResponse() throws {
        let data = Data(#"""
        {"session":"s3cr3t","account":{"email":"vous@exemple.fr","trial_ends_at":"2026-12-27T10:00:00.5Z","plan":"trial"}}
        """#.utf8)
        let response = try SouffleAPIRequest.decode(SessionResponse.self, from: data)
        #expect(response.session == "s3cr3t")
        #expect(response.account.email == "vous@exemple.fr")
        #expect(response.account.plan == "trial")
    }

    @Test("The answer to a link names the request its code belongs to")
    func linkAnswer() throws {
        let data = Data(#"{"request_id":"6f1c2a8e-0000-4000-8000-000000000001"}"#.utf8)
        let answer = try SouffleAPIRequest.decode(SignInLinkResponse.self, from: data)
        #expect(answer.requestId == UUID(uuidString: "6F1C2A8E-0000-4000-8000-000000000001"))
    }

    @Test("The free week is read, before and after its first use")
    func freeWeek() throws {
        let read = { (week: String) in
            try SouffleAPIRequest.decode(Account.self, from: Data(
                #"{"email":"a@b.fr","trial_ends_at":"2026-12-27T10:00:00Z","plan":"free","free_week":\#(week)}"#.utf8)).freeWeek
        }
        #expect(try read(#"{"words_left":1000,"meeting_seconds_left":1800,"resets_at":null}"#) == .untouched)
        let begun = try read(#"{"words_left":380,"meeting_seconds_left":600,"resets_at":"2026-12-27T10:00:00Z"}"#)
        #expect(begun?.wordsLeft == 380)
        #expect(begun?.resetsAt != nil)
    }

    @Test("A plan this version does not know is kept as text")
    func unknownPlan() throws {
        let account = try SouffleAPIRequest.decode(Account.self, from: Data(
            #"{"email":"a@b.fr","trial_ends_at":"2026-12-27T10:00:00Z","plan":"team"}"#.utf8))
        #expect(account.plan == "team")
    }
}
