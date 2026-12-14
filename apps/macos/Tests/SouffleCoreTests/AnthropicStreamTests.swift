import Foundation
import Testing
@testable import SouffleCore

@Suite("Anthropic stream")
struct AnthropicStreamTests {
    private func events(_ text: String) -> [AnthropicStream.Event] {
        var stream = AnthropicStream()
        return text.utf8.compactMap { stream.read($0) }
    }

    private func delta(_ text: String) -> String {
        "event: content_block_delta\ndata: {\"type\":\"content_block_delta\",\"index\":1,\"delta\":{\"type\":\"text_delta\",\"text\":\"\(text)\"}}\n\n"
    }

    private func end(_ reason: String) -> String {
        "data: {\"type\":\"message_delta\",\"delta\":{\"stop_reason\":\"\(reason)\"},\"usage\":{\"output_tokens\":12}}\n\ndata: {\"type\":\"message_stop\"}\n\n"
    }

    @Test func textArrivesInOrderThenEnds() {
        #expect(events(delta("Le 22 ") + delta("janvier.") + end("end_turn")) == [.text("Le 22 "), .text("janvier."), .ended(.complete)])
    }

    /// Un accent coupé entre deux paquets réseau, un séparateur Unicode permis dans le JSON, des lignes en CRLF.
    @Test func aLineEndsOnlyAtALineFeed() {
        #expect(events(delta("décidé\u{2028}à l’oral")) == [.text("décidé\u{2028}à l’oral")])
        #expect(events(delta("oui").replacingOccurrences(of: "\n", with: "\r\n")) == [.text("oui")])
    }

    @Test func thinkingPingsAndUnknownEventsAreIgnored() {
        let noise = """
        event: ping
        data: {"type":"ping"}
        data: {"type":"message_start","message":{"usage":{"input_tokens":3}}}
        data: {"type":"content_block_start","index":0,"content_block":{"type":"fallback"}}
        data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hmm"}}
        data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"x"}}
        data: {"type":"something_new"}
        data: not json
        : comment

        """
        #expect(events(noise) == [])
    }

    @Test func theEndSaysWhy() {
        #expect(events(delta("a") + end("max_tokens")).last == .ended(.cutOff))
        #expect(events(delta("a") + end("refusal")).last == .ended(.refused))
        // Sans `message_stop`, rien ne dit que la réponse est finie : c'est à l'appelant de la dire coupée.
        #expect(events(delta("a")) == [.text("a")])
    }

    @Test func anErrorInsideTheStreamIsAFailure() {
        #expect(events("data: {\"type\":\"error\",\"error\":{\"type\":\"overloaded_error\",\"message\":\"Overloaded\"}}\n")
            == [.failed(.overloaded, apiMessage: "Overloaded")])
        #expect(events("data: {\"type\":\"error\",\"error\":{\"type\":\"api_error\",\"message\":\"\"}}\n")
            == [.failed(.server(status: 500), apiMessage: "")])
    }
}
