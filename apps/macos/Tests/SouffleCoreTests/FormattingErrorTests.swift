import Foundation
import Testing
import SouffleCore

/// Fige ce que la pastille de dictée affiche quand Claude échoue, depuis que la requête est partagée avec la
/// correction en direct : mêmes statuts, mêmes erreurs, mêmes chaînes qu'avant.
@Suite("Dictation pill messages for Claude failures")
struct FormattingErrorTests {
    private func pill(status: Int, message: String) throws -> String? {
        let body = try JSONSerialization.data(withJSONObject: ["type": "error", "error": ["type": "x", "message": message]])
        let error = try #require(AnthropicResponse(status: status, data: body).error)
        return FormattingError.anthropic(error).errorDescription
    }

    @Test("401: key refused")
    func keyRejected() throws {
        #expect(try pill(status: 401, message: "invalid x-api-key") == "Clé Anthropic refusée")
    }

    @Test("429 and 529: overloaded")
    func overloaded() throws {
        #expect(try pill(status: 429, message: "rate limited") == "Claude surchargé, réessayez")
        #expect(try pill(status: 529, message: "Overloaded") == "Claude surchargé, réessayez")
    }

    @Test("Credit, missing key and server errors keep their messages")
    func others() throws {
        #expect(try pill(status: 400, message: "Your credit balance is too low") == "Crédit Anthropic épuisé")
        #expect(try pill(status: 500, message: "") == "Erreur de mise en forme")
        #expect(FormattingError.anthropic(.missingAPIKey).errorDescription == "Clé Anthropic manquante")
    }

    @Test("A refusal gives no text; in command mode it says Claude did not follow the instruction")
    func refusal() throws {
        let body = try JSONSerialization.data(withJSONObject: ["stop_reason": "refusal", "content": []])
        #expect(AnthropicResponse(status: 200, data: body) == .refused)
        #expect(FormattingError.declined.errorDescription == "Claude n’a pas suivi cette consigne")
    }

    @Test("Offline and timeout show the system's own message, as when URLError reached the pill directly")
    func network() {
        let offline = URLError(.notConnectedToInternet)
        #expect(FormattingError.anthropic(AnthropicError(offline)).errorDescription == offline.localizedDescription)
        let timedOut = URLError(.timedOut)
        #expect(FormattingError.anthropic(AnthropicError(timedOut)).errorDescription == timedOut.localizedDescription)
    }
}
