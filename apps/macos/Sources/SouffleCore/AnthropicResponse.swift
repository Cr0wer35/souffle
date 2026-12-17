import Foundation

/// Ce que répond l'API Messages d'Anthropic par le relais de Souffle, lu sans réseau : le texte de Claude, un texte coupé,
/// un refus, rien, ou une erreur, qui a les codes de notre serveur.
public enum AnthropicResponse: Equatable, Sendable {
    /// Les blocs de texte, joints et sans espaces autour.
    case text(String)
    /// La limite de jetons a coupé la réponse (`stop_reason` « max_tokens ») : le texte écrit jusque-là, peut-être vide.
    case cutOff(String)
    /// Claude a refusé de répondre (`stop_reason` « refusal »).
    case refused
    /// Aucun texte (ou un corps illisible).
    case empty
    /// Statut autre que 200.
    case failed(SouffleAPIError)

    public init(status: Int, data: Data) {
        guard status == 200 else {
            self = .failed(SouffleAPIError(status: status, body: data))
            return
        }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let stopReason = object["stop_reason"] as? String
        if stopReason == "refusal" {
            self = .refused
            return
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stopReason == "max_tokens" {
            self = .cutOff(text)
        } else {
            self = text.isEmpty ? .empty : .text(text)
        }
    }
}
