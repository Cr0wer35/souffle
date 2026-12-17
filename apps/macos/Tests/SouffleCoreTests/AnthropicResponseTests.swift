import Foundation
import Testing
import SouffleCore

@Suite("AnthropicResponse")
struct AnthropicResponseTests {
    private func response(_ status: Int, _ object: [String: Any]) throws -> AnthropicResponse {
        AnthropicResponse(status: status, data: try JSONSerialization.data(withJSONObject: object))
    }

    @Test("Text blocks are joined and trimmed, other blocks ignored")
    func text() throws {
        let reply = try response(200, ["stop_reason": "end_turn", "content": [
            ["type": "thinking", "thinking": "hmm"],
            ["type": "text", "text": "  Bonjour"],
            ["type": "text", "text": " à tous.\n"],
        ]])
        #expect(reply == .text("Bonjour à tous."))
    }

    @Test("A refusal and an empty reply give no text")
    func noText() throws {
        #expect(try response(200, ["stop_reason": "refusal", "content": [["type": "text", "text": "Non."]]]) == .refused)
        #expect(try response(200, ["stop_reason": "end_turn", "content": [["type": "text", "text": "  "]]]) == .empty)
        #expect(AnthropicResponse(status: 200, data: Data("not json".utf8)) == .empty)
    }

    @Test("Cut off by max_tokens: the text so far, told apart from a finished reply")
    func cutOff() throws {
        #expect(try response(200, ["stop_reason": "max_tokens", "content": [["type": "text", "text": " {\"notes\": [ "]]])
                == .cutOff("{\"notes\": ["))
        #expect(try response(200, ["stop_reason": "max_tokens", "content": [["type": "thinking", "thinking": "hmm"]]])
                == .cutOff(""))
    }

    @Test("Any other status is an error of our server, even without a body")
    func failed() throws {
        #expect(try response(402, ["code": "weekly_limit_reached"]) == .failed(.weeklyLimitReached))
        #expect(AnthropicResponse(status: 503, data: Data()) == .failed(.upstreamUnavailable))
        #expect(AnthropicResponse(status: 0, data: Data()) == .failed(.internal))
    }
}
