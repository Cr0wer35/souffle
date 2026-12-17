import Foundation
@testable import SouffleCore
import Testing

@Suite("ServiceAccess")
struct ServiceAccessTests {
    private let bothKeys = APIKeyBundle(keys: ["elevenlabs-api-key": "sk_eleven", "anthropic-api-key": "sk-ant-x"])

    @Test("Both keys and no answer give no access, with or without a session")
    func keysWithoutAnswer() {
        for bundle in [bothKeys, bothKeys.settingSession("s")] {
            #expect(bundle.awaitsAnswer(nil))
            #expect(ServiceAccess(bundle, keysAnswer: nil) == .missing)
        }
    }

    @Test("Once accepted, the session is used, and the keys never: without a session there is nothing")
    func accepted() {
        #expect(!bothKeys.awaitsAnswer(.accepted))
        #expect(ServiceAccess(bothKeys.settingSession("s"), keysAnswer: .accepted) == .souffle(session: "s"))
        #expect(ServiceAccess(bothKeys, keysAnswer: .accepted) == .missing)
    }

    /// Effacer ses clés n'est pas accepter que ses textes passent par notre serveur.
    @Test("Keys erased before an answer still give no access until it is given")
    func erasedWithoutAnswer() {
        let erased = bothKeys.settingSession("s").erasingKeys()
        #expect(erased == APIKeyBundle().settingSession("s"), "the session stays")
        #expect(erased.awaitsAnswer(.owed))
        #expect(ServiceAccess(erased, keysAnswer: .owed) == .missing)
        #expect(ServiceAccess(erased, keysAnswer: .accepted) == .souffle(session: "s"))
    }

    @Test("Without both keys nothing is asked: the session, or nothing")
    func session() {
        let others = [APIKeyBundle()] + ["elevenlabs-api-key", "anthropic-api-key"].map { APIKeyBundle(keys: [$0: "k"]) }
        for bundle in others {
            #expect(!bundle.awaitsAnswer(nil))
            #expect(ServiceAccess(bundle.settingSession("s"), keysAnswer: nil) == .souffle(session: "s"))
            #expect(ServiceAccess(bundle, keysAnswer: nil) == .missing)
        }
        #expect(ServiceAccess.souffle(session: "s").isReady)
        #expect(!ServiceAccess.missing.isReady)
    }
}

/// Où part une requête à Claude, et ce que disent ses échecs.
@Suite("Claude requests through the relay")
struct MessagesAccessTests {
    private let api = SouffleAPIRequest(baseURL: URL(string: "http://localhost:18080")!, appVersion: "0.1.0")
    private let session = ServiceAccess.souffle(session: "s3cr3t")

    private func request(_ access: ServiceAccess, _ model: FormattingModel) throws -> URLRequest {
        try AnthropicRequest.urlRequest(access: access, api: api, model: model, body: Data("{}".utf8), timeout: 5)
    }

    @Test("A session goes through the relay, without any provider key or version")
    func relayed() throws {
        let request = try request(session, .fast)
        #expect(request.url?.absoluteString == "http://localhost:18080/v1/messages")
        #expect(request.httpMethod == "POST")
        #expect(request.timeoutInterval == 5)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer s3cr3t")
        #expect(request.value(forHTTPHeaderField: "X-Souffle-Version") == "0.1.0")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == nil)
        #expect(request.value(forHTTPHeaderField: "anthropic-beta") == nil)
    }

    @Test("Only Sonnet asks for the server fallback")
    func fallbackBeta() throws {
        #expect(try request(session, .careful).value(forHTTPHeaderField: "anthropic-beta") == "server-side-fallback-2026-07-01")
    }

    @Test("Without any access, nothing is built")
    func missing() {
        #expect(throws: AnthropicError.souffle(.signedOut)) { try request(.missing, .fast) }
    }

    /// Les champs et les plafonds que `server/src/relay/allowlist.rs` accepte : au-delà, le relais refuse tout.
    @Test("Every body the app sends is within the relay's allowlist")
    func allowlist() {
        let allowed: Set<String> = ["model", "max_tokens", "system", "messages", "output_config", "thinking", "fallbacks", "metadata"]
        for (model, cap) in [(FormattingModel.fast, 8_000), (.careful, 16_000)] {
            #expect(model.maximumTokens == cap)
            let body = AnthropicRequest.body(system: "S", userMessage: "U", model: model, maxTokens: 50_000,
                                             disablesThinking: model.allowsDisablingThinking, outputSchema: ["type": "object"])
            #expect(Set(body.keys).isSubset(of: allowed))
            #expect(body["max_tokens"] as? Int == cap)
        }
    }

    @Test("A refusal of the relay is ours, never a refused Anthropic key")
    func relayErrors() {
        func failure(_ status: Int, _ code: String) -> AnthropicResponse {
            AnthropicResponse(status: status, data: Data(#"{"code":"\#(code)","message":"m"}"#.utf8))
        }
        #expect(failure(401, "signed_out") == .failed(.signedOut))
        #expect(failure(402, "weekly_limit_reached") == .failed(.weeklyLimitReached))
        #expect(failure(429, "daily_limit_reached") == .failed(.dailyLimitReached))
        #expect(failure(503, "upstream_unavailable") == .failed(.upstreamUnavailable))
    }

    @Test("A network failure names our server")
    func network() {
        #expect(AnthropicError(URLError(.cannotConnectToHost)) == .souffle(.offline))
        #expect(AnthropicError(URLError(.timedOut)) == .souffle(.timeout))
    }
}
