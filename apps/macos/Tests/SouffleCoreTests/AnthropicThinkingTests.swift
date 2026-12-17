import Foundation
import Testing
import SouffleCore

@Suite("Thinking retry rule")
struct AnthropicThinkingTests {
    @Test("Thinking is turned off only for a model that accepts it, until the API has refused it once")
    func firstAttempt() {
        #expect(AnthropicThinking.disablesThinking(model: .fast, refusedBefore: false))
        #expect(!AnthropicThinking.disablesThinking(model: .fast, refusedBefore: true))
        #expect(!AnthropicThinking.disablesThinking(model: .careful, refusedBefore: false))
    }

    @Test("Retry with thinking only after a 400 about thinking on a request that had turned it off")
    func retry() {
        let thinking = AnthropicError(status: 400, message: "thinking.type: disabled is not supported")
        #expect(AnthropicThinking.retriesWithThinking(after: thinking, disabledThinking: true))
        #expect(!AnthropicThinking.retriesWithThinking(after: thinking, disabledThinking: false))
        #expect(!AnthropicThinking.retriesWithThinking(after: .overloaded, disabledThinking: true))
        #expect(!AnthropicThinking.retriesWithThinking(after: .keyRejected, disabledThinking: true))
        #expect(!AnthropicThinking.retriesWithThinking(after: AnthropicError(URLError(.timedOut)), disabledThinking: true))
    }
}
