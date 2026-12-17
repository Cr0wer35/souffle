import Foundation
import Testing
import SouffleCore

/// Ce que la pastille de dictée affiche quand Claude échoue.
@Suite("Dictation pill messages for Claude failures")
struct FormattingErrorTests {
    private func pill(_ error: AnthropicError) -> String? { FormattingError.anthropic(error).errorDescription }

    @Test("A refusal of our server, or its absence, is said with its own words")
    func server() {
        #expect(pill(.souffle(.weeklyLimitReached)) == "Semaine gratuite utilisée")
        #expect(pill(AnthropicError(URLError(.notConnectedToInternet))) == "Serveur Souffle injoignable")
    }

    @Test("Claude stopping halfway")
    func halfway() {
        #expect(pill(.overloaded) == "Trop de demandes, réessayez")
        #expect(pill(.interrupted) == "Erreur de mise en forme")
    }

    @Test("A refusal gives no text; in command mode it says the instruction was not followed")
    func refusal() throws {
        let body = try JSONSerialization.data(withJSONObject: ["stop_reason": "refusal", "content": []])
        #expect(AnthropicResponse(status: 200, data: body) == .refused)
        #expect(FormattingError.declined.errorDescription == "Consigne non suivie, réessayez")
    }
}
