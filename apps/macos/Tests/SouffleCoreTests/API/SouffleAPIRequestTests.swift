import Foundation
import SouffleCore
import Testing

@Suite("SouffleAPIRequest")
struct SouffleAPIRequestTests {
    private let api = SouffleAPIRequest(baseURL: URL(string: "http://localhost:18080")!, appVersion: "0.1.0")

    @Test("Every request names the app version, even without a session")
    func versionAlways() {
        let request = api.urlRequest(.post, "v1/auth/link", body: Data("{}".utf8))
        #expect(request.url?.absoluteString == "http://localhost:18080/v1/auth/link")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "X-Souffle-Version") == "0.1.0")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.httpBody == Data("{}".utf8))
    }

    @Test("A session goes in a Bearer header; a request without body has no content type")
    func bearer() {
        let request = api.urlRequest(.get, "v1/me", session: "abc")
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer abc")
        #expect(request.value(forHTTPHeaderField: "X-Souffle-Version") == "0.1.0")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == nil)
        #expect(request.httpBody == nil)
    }

    @Test("A base URL with a trailing slash or a path still joins cleanly")
    func joins() {
        let slash = SouffleAPIRequest(baseURL: URL(string: "https://example.com/")!, appVersion: "1")
        #expect(slash.urlRequest(.delete, "v1/session").url?.absoluteString == "https://example.com/v1/session")
        let path = SouffleAPIRequest(baseURL: URL(string: "https://example.com/api")!, appVersion: "1")
        #expect(path.urlRequest(.delete, "v1/me").url?.absoluteString == "https://example.com/api/v1/me")
    }

    @Test("Dates are read with or without fractions of a second")
    func dates() throws {
        let micro = try SouffleAPIRequest.decode(Account.self, from: Data(
            #"{"email":"a@b.fr","trial_ends_at":"2026-12-27T10:00:00.123456Z","plan":"trial"}"#.utf8))
        let whole = try SouffleAPIRequest.decode(Account.self, from: Data(
            #"{"email":"a@b.fr","trial_ends_at":"2026-12-27T10:00:00Z","plan":"trial"}"#.utf8))
        let offset = try SouffleAPIRequest.decode(Account.self, from: Data(
            #"{"email":"a@b.fr","trial_ends_at":"2026-12-27T11:00:00+01:00","plan":"trial"}"#.utf8))
        #expect(abs(micro.trialEndsAt.timeIntervalSince(whole.trialEndsAt) - 0.123456) < 0.001)
        #expect(offset.trialEndsAt == whole.trialEndsAt)
        #expect(whole.trialEndsAt == Date(timeIntervalSince1970: 1_798_365_600))
    }

    @Test("A date that is not RFC 3339 is refused")
    func badDate() {
        #expect(throws: DecodingError.self) {
            try SouffleAPIRequest.decode(Account.self, from: Data(
                #"{"email":"a@b.fr","trial_ends_at":"27/12/2026","plan":"trial"}"#.utf8))
        }
    }
}

@Suite("SouffleAPIError")
struct SouffleAPIErrorTests {
    private func error(_ status: Int, _ body: String) -> SouffleAPIError {
        SouffleAPIError(status: status, body: Data(body.utf8))
    }

    @Test("Each code of the server is read once", arguments: [
        ("invalid_request", SouffleAPIError.invalidRequest), ("invalid_link", .invalidLink),
        ("expired_link", .expiredLink), ("invalid_code", .invalidCode), ("rate_limited", .rateLimited),
        ("signed_out", .signedOut), ("upgrade_required", .upgradeRequired),
        ("upstream_unavailable", .upstreamUnavailable), ("internal", .internal),
        ("weekly_limit_reached", .weeklyLimitReached), ("daily_limit_reached", .dailyLimitReached),
        ("free_budget_reached", .freeBudgetReached), ("account_blocked", .accountBlocked),
    ])
    func codes(code: String, expected: SouffleAPIError) {
        #expect(error(418, #"{"code":"\#(code)","message":"detail"}"#) == expected)
    }

    @Test("An unknown code or an unreadable body falls back on the status", arguments: [
        (400, SouffleAPIError.invalidRequest), (401, .signedOut), (426, .upgradeRequired), (429, .rateLimited),
        (502, .upstreamUnavailable), (503, .upstreamUnavailable), (500, .internal), (402, .weeklyLimitReached),
    ])
    func fallback(status: Int, expected: SouffleAPIError) {
        #expect(error(status, #"{"code":"from_the_future","message":"later server"}"#) == expected)
        #expect(error(status, "<html>Bad Gateway</html>") == expected)
        #expect(error(status, "") == expected)
    }

    @Test("The server cannot claim a network failure")
    func networkCodesAreLocal() {
        #expect(error(500, #"{"code":"offline","message":""}"#) == .internal)
        #expect(error(500, #"{"code":"timeout","message":""}"#) == .internal)
    }

    @Test("Network failures: a timeout is told apart, the rest is unreachable")
    func urlErrors() {
        #expect(SouffleAPIError(URLError(.timedOut)) == .timeout)
        #expect(SouffleAPIError(URLError(.notConnectedToInternet)) == .offline)
        #expect(SouffleAPIError(URLError(.cannotConnectToHost)) == .offline)
        #expect(SouffleAPIError(URLError(.cannotFindHost)) == .offline)
    }

    @Test("The sign-in messages say what to do next")
    func messages() {
        #expect(SouffleAPIError.invalidLink.message.contains("Demandez un nouveau lien"))
        #expect(SouffleAPIError.expiredLink.message.contains("Demandez un nouveau lien"))
        #expect(SouffleAPIError.invalidCode.message.contains("code du dernier e-mail"))
        #expect(SouffleAPIError.accountBlocked.message == "Votre compte Souffle est bloqué. Écrivez-nous.", "it says what is left to do")
        #expect(SouffleAPIError.freeBudgetReached.message.contains("Revenez demain"))
        #expect(SouffleAPIError.offline.localizedDescription == SouffleAPIError.offline.message)
        for error in SouffleAPIError.allCases {
            for text in [error.message, error.pillMessage, error.pastedAsIsMessage] {
                #expect(!text.contains("'"), "typographic apostrophe in \(error)")
                #expect(!text.contains(" :"), "non-breaking space before a colon in \(error)")
                #expect(!text.contains(" ;"), "non-breaking space before a semicolon in \(error)")
            }
        }
    }

    /// Sans serveur à joindre, proposer un compte mènerait à « Impossible de joindre Souffle ».
    @Test("Accounts are offered only once there is a server to reach")
    func serverExists() throws {
        #expect(!SouffleAPIRequest.reachesServer(at: URL(string: "https://api.souffle.invalid")!))
        #expect(SouffleAPIRequest.reachesServer(at: URL(string: "http://localhost:18080")!))
        #expect(SouffleAPIRequest.reachesServer(at: SouffleAPIRequest.releaseBaseURL))
        #expect(SouffleAPIRequest.releaseBaseURL.absoluteString == "https://api.trysouffle.com")
    }

    @Test("The pill has one line: every text fits, and the ones of the plan are exact")
    func pillMessages() {
        for error in SouffleAPIError.allCases {
            for text in [error.pillMessage, error.pastedAsIsMessage] {
                #expect(text.count <= 42, "\(error) is cut in the pill")
            }
        }
        #expect(SouffleAPIError.offline.pillMessage == "Serveur Souffle injoignable")
        #expect(SouffleAPIError.timeout.pillMessage == "Serveur Souffle injoignable")
        #expect(SouffleAPIError.weeklyLimitReached.pillMessage == "Semaine gratuite utilisée")
        #expect(SouffleAPIError.dailyLimitReached.pillMessage.contains("Limite du jour"))
    }

    @Test("Waiting a few seconds can only help with a busy or unreachable server")
    func retry() {
        let retried = SouffleAPIError.allCases.filter(\.mayPassOnRetry)
        #expect(Set(retried) == [.rateLimited, .upstreamUnavailable, .internal, .offline, .timeout])
    }
}
