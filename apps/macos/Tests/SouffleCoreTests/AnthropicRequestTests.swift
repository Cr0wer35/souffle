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

    @Test("Sonnet body: server fallback, thinking left to the model")
    func sonnetBody() throws {
        let body = AnthropicRequest.body(system: "S", userMessage: "U", model: .careful, maxTokens: 8000, disablesThinking: false)
        #expect(try json(body) == #"{"fallbacks":"default","max_tokens":8000,"messages":[{"content":"U","role":"user"}],"model":"claude-sonnet-5-5","output_config":{"effort":"low"},"system":"S"}"#)
    }

    @Test("Notes body: Sonnet, medium effort, the notes schema as structured output")
    func notesBody() throws {
        let body = AnthropicRequest.body(system: "S", userMessage: "U", model: .careful, maxTokens: 16_000,
                                         disablesThinking: false, effort: .medium, outputSchema: ["type": "object"])
        #expect(try json(body) == #"{"fallbacks":"default","max_tokens":16000,"messages":[{"content":"U","role":"user"}],"model":"claude-sonnet-5-5","output_config":{"effort":"medium","format":{"schema":{"type":"object"},"type":"json_schema"}},"system":"S"}"#)
    }

    @Test("A cached context goes first in a block of its own, with the only breakpoint; the reply is streamed")
    func cachedAndStreamed() throws {
        let body = AnthropicRequest.body(system: "S", cachedContext: "M", userMessage: "Q", model: .careful, maxTokens: 100,
                                         disablesThinking: false, streams: true)
        #expect(try json(body) == #"{"fallbacks":"default","max_tokens":100,"messages":[{"content":[{"cache_control":{"type":"ephemeral"},"text":"M","type":"text"},{"text":"Q","type":"text"}],"role":"user"}],"model":"claude-sonnet-5-5","output_config":{"effort":"low"},"stream":true,"system":"S"}"#)
    }

    @Test("Thinking is only turned off when asked, even for Haiku (retry path)")
    func thinkingOnRetry() {
        let body = AnthropicRequest.body(system: "S", userMessage: "U", model: .fast, maxTokens: 10, disablesThinking: false)
        #expect(body["thinking"] == nil)
        #expect(body["max_tokens"] as? Int == 10)
    }

    @Test("Headers carry the key and version; the fallback beta only for Sonnet")
    func headers() {
        let haiku = AnthropicRequest.headers(apiKey: "k", model: .fast)
        #expect(haiku == ["content-type": "application/json", "x-api-key": "k", "anthropic-version": "2026-10-21"])
        let sonnet = AnthropicRequest.headers(apiKey: "k", model: .careful)
        #expect(sonnet["anthropic-beta"] == "server-side-fallback-2026-07-01")
        #expect(sonnet.count == 4)
    }

    @Test("Messages API address")
    func address() {
        #expect(AnthropicRequest.url.absoluteString == "https://api.anthropic.com/v1/messages")
    }
}
