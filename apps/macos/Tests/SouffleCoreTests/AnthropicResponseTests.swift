import Foundation
import Testing
import SouffleCore

/// Fige la lecture de la réponse et les erreurs telles que la mise en forme les produisait avant d'être partagée :
/// mêmes statuts, mêmes erreurs, donc mêmes messages dans la pastille.
@Suite("AnthropicResponse")
struct AnthropicResponseTests {
    private func response(_ status: Int, _ object: [String: Any]) throws -> AnthropicResponse {
        AnthropicResponse(status: status, data: try JSONSerialization.data(withJSONObject: object))
    }

    private func apiError(_ status: Int, _ message: String) throws -> AnthropicResponse {
        try response(status, ["type": "error", "error": ["type": "x", "message": message]])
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

    @Test("401 and 403: key rejected")
    func keyRejected() throws {
        #expect(try apiError(401, "invalid x-api-key") == .failed(.keyRejected, apiMessage: "invalid x-api-key"))
        #expect(try apiError(403, "forbidden") == .failed(.keyRejected, apiMessage: "forbidden"))
    }

    @Test("429 and 529: overloaded")
    func overloaded() throws {
        #expect(try apiError(429, "rate limited") == .failed(.overloaded, apiMessage: "rate limited"))
        #expect(try apiError(529, "Overloaded") == .failed(.overloaded, apiMessage: "Overloaded"))
    }

    @Test("400: thinking setting refused first, then credit, else a server error")
    func badRequest() throws {
        let thinking = "thinking.type: disabled is not supported for this model"
        #expect(try apiError(400, thinking) == .failed(.invalidRequest(message: thinking), apiMessage: thinking))
        let credit = "Your credit balance is too low"
        #expect(try apiError(400, credit) == .failed(.noCredit, apiMessage: credit))
        #expect(try apiError(400, "max_tokens too large") == .failed(.server(status: 400), apiMessage: "max_tokens too large"))
    }

    @Test("Any other status is a server error, even without a body")
    func server() {
        #expect(AnthropicResponse(status: 500, data: Data()) == .failed(.server(status: 500), apiMessage: ""))
        #expect(AnthropicResponse(status: 0, data: Data()) == .failed(.server(status: 0), apiMessage: ""))
    }

    @Test("Network errors: timed out apart, everything else offline, the system error kept")
    func network() {
        let timedOut = URLError(.timedOut)
        #expect(AnthropicError(timedOut) == .timeout(timedOut))
        let offline = URLError(.notConnectedToInternet)
        #expect(AnthropicError(offline) == .offline(offline))
    }
}
