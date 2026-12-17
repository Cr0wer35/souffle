import Foundation
@testable import SouffleCore
import Testing

@Suite("ServiceAccess")
struct ServiceAccessTests {
    /// Ce que le Trousseau garde encore de qui avait ses propres clés.
    private let formerKeys = APIKeyBundle(keys: ["elevenlabs-api-key": "sk_eleven", "anthropic-api-key": "sk-ant-x"])

    @Test("The session is the one way in, with or without former keys")
    func session() {
        for bundle in [APIKeyBundle(), formerKeys] {
            #expect(ServiceAccess(bundle.settingSession("s")) == .souffle(session: "s"))
            #expect(ServiceAccess(bundle.settingSession("s")).isReady)
        }
    }

    @Test("Without a session nothing leaves, even with former keys")
    func missing() {
        for bundle in [APIKeyBundle(), formerKeys, formerKeys.settingSession("s").settingSession(nil)] {
            #expect(ServiceAccess(bundle) == .missing)
            #expect(!ServiceAccess(bundle).isReady)
        }
    }

    @Test("Signing in and out leaves the former keys where they are")
    func formerKeysStay() {
        #expect(formerKeys.settingSession("s").settingSession(nil) == formerKeys)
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

    /// Les champs et les plafonds que `apps/api/src/relay/allowlist.rs` accepte : au-delà, le relais refuse tout.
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
