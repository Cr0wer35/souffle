import Foundation
import SouffleCore

/// Pose une question sur une réunion à Claude (Sonnet : Haiku se trompe de personne, `scripts/meeting-claude`) et rend la
/// réponse au fil de l'eau. Ni l'une ni l'autre ne passe dans les journaux.
struct MeetingAnswerer: Sendable {
    private static let maxTokens = 4_000
    private static let timeout: Duration = .seconds(60)

    let access: @MainActor @Sendable () -> ServiceAccess

    @MainActor
    func answer(_ request: MeetingQuestion.Request, write: @escaping @MainActor (String) -> Void) async -> MeetingConversation.Ending {
        do {
            // Finie, la réunion se garde quelques minutes chez Anthropic : les questions suivantes coûtent bien moins.
            // En cours, elle change à chaque question : la garder coûterait plus cher.
            let end = try await AnthropicClient(access: access()).stream(.init(
                system: request.system, cachedContext: request.meetingIsOver ? request.meeting : nil,
                userMessage: request.meetingIsOver ? request.question : request.meeting + "\n" + request.question,
                model: .careful, maxTokens: Self.maxTokens, timeout: Self.timeout, log: Log.meetings), onText: write)
            return switch end {
            case .complete: .whole
            case .cutOff: .cut
            case .refused: .refused
            }
        } catch {
            return .failed(error.meetingReason)
        }
    }
}

extension AnthropicError {
    /// Libellé court, gardé avec la réunion quand c'est son compte rendu qui manque : jamais le message de l'API.
    var meetingReason: String {
        switch self {
        case .keyRejected, .noCredit, .overloaded, .souffle:
            FormattingError.anthropic(self).errorDescription ?? "Souffle n’a pas pu répondre"
        case .offline: "Connexion impossible"
        case .timeout: "La réponse n’est pas arrivée à temps"
        case .server, .invalidRequest: "Souffle n’a pas pu répondre"
        }
    }
}
