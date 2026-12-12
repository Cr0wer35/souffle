import Foundation

/// Ce que répond l'API Messages d'Anthropic, lu sans réseau : le texte de Claude, un refus, rien, ou une erreur.
public enum AnthropicResponse: Equatable, Sendable {
    /// Les blocs de texte, joints et sans espaces autour.
    case text(String)
    /// Claude a refusé de répondre (`stop_reason` « refusal »).
    case refused
    /// Aucun texte (ou un corps illisible).
    case empty
    /// Statut autre que 200 ; `apiMessage` est le message d'erreur de l'API, pour les journaux.
    case failed(AnthropicError, apiMessage: String)

    public init(status: Int, data: Data) {
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard status == 200 else {
            let message = (object["error"] as? [String: Any])?["message"] as? String ?? ""
            self = .failed(AnthropicError(status: status, message: message), apiMessage: message)
            return
        }
        if object["stop_reason"] as? String == "refusal" {
            self = .refused
            return
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self = text.isEmpty ? .empty : .text(text)
    }

    public var error: AnthropicError? {
        if case .failed(let error, _) = self { return error }
        return nil
    }
}
