import Foundation
import SouffleCore

/// Pose une question sur une réunion à Claude (Opus : Haiku se trompe de personne, `scripts/meeting-claude`). Ni la
/// question ni la réponse ne sont gardées ou écrites dans les journaux.
struct MeetingAnswerer: Sendable {
    private static let maxTokens = 4_000
    private static let timeout: Duration = .seconds(60)

    let access: @MainActor @Sendable () -> ServiceAccess

    /// La réponse, ou la phrase qui dit pourquoi il n'y en a pas.
    @MainActor
    func answer(_ request: (system: String, user: String)) async -> Result<MeetingAnswer, Failure> {
        do {
            let reply = try await AnthropicClient(access: access()).send(
                system: request.system, userMessage: request.user, model: .careful, maxTokens: Self.maxTokens,
                timeout: Self.timeout, log: Log.meetings)
            let answer = MeetingAnswer(reply ?? "")
            return answer.blocks.isEmpty ? .failure(Failure(reason: "Claude n’a pas répondu à cette question")) : .success(answer)
        } catch {
            return .failure(Failure(reason: error.meetingReason))
        }
    }

    struct Failure: Error {
        let reason: String
    }
}

extension AnthropicError {
    /// Libellé court, gardé avec la réunion quand c'est son compte rendu qui manque : jamais le message de l'API.
    var meetingReason: String {
        switch self {
        case .keyRejected, .noCredit, .overloaded, .souffle:
            FormattingError.anthropic(self).errorDescription ?? "Claude n’a pas pu répondre"
        case .offline: "Connexion impossible"
        case .timeout: "Claude n’a pas répondu à temps"
        case .server, .invalidRequest: "Claude n’a pas pu répondre"
        }
    }
}
