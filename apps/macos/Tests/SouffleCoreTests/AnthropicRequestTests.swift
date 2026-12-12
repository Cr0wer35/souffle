import Foundation
import Testing
import SouffleCore

/// Fige la requête envoyée par la mise en forme avant qu'elle ne soit partagée : un changement ici change la dictée.
@Suite("AnthropicRequest")
struct AnthropicRequestTests {
    private func json(_ object: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    @Test("Haiku body: low effort, thinking off, no server fallback")
    func haikuBody() throws {
        let body = AnthropicRequest.body(system: "S", userMessage: "U", model: .fast, maxTokens: 8000, disablesThinking: true)
        #expect(try json(body) == #"{"max_tokens":8000,"messages":[{"content":"U","role":"user"}],"model":"claude-haiku-5-5","output_config":{"effort":"low"},"system":"S","thinking":{"type":"disabled"}}"#)
    }

    @Test("Opus body: server fallback, thinking left to the model")
    func opusBody() throws {
        let body = AnthropicRequest.body(system: "S", userMessage: "U", model: .careful, maxTokens: 8000, disablesThinking: false)
        #expect(try json(body) == #"{"fallbacks":"default","max_tokens":8000,"messages":[{"content":"U","role":"user"}],"model":"claude-opus-5-5","output_config":{"effort":"low"},"system":"S"}"#)
    }

    @Test("Thinking is only turned off when asked, even for Haiku (retry path)")
    func thinkingOnRetry() {
        let body = AnthropicRequest.body(system: "S", userMessage: "U", model: .fast, maxTokens: 10, disablesThinking: false)
        #expect(body["thinking"] == nil)
        #expect(body["max_tokens"] as? Int == 10)
    }

    @Test("Headers carry the key and version; the fallback beta only for Opus")
    func headers() {
        let haiku = AnthropicRequest.headers(apiKey: "k", model: .fast)
        #expect(haiku == ["content-type": "application/json", "x-api-key": "k", "anthropic-version": "2026-10-21"])
        let opus = AnthropicRequest.headers(apiKey: "k", model: .careful)
        #expect(opus["anthropic-beta"] == "server-side-fallback-2026-07-01")
        #expect(opus.count == 4)
    }

    @Test("Messages API address")
    func address() {
        #expect(AnthropicRequest.url.absoluteString == "https://api.anthropic.com/v1/messages")
    }
}
