import Foundation

/// Ce que répond l'API Messages d'Anthropic, lu sans réseau : le texte de Claude, un texte coupé, un refus, rien, ou
/// une erreur.
public enum AnthropicResponse: Equatable, Sendable {
    /// Les blocs de texte, joints et sans espaces autour.
    case text(String)
    /// La limite de jetons a coupé la réponse (`stop_reason` « max_tokens ») : le texte écrit jusque-là, peut-être vide.
    case cutOff(String)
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

    /// La réponse, lue selon celui qui a été appelé : réussie, c'est celle d'Anthropic dans les deux cas ; en échec, le
    /// serveur de Souffle a ses propres codes.
    public init(status: Int, data: Data, access: ServiceAccess) {
        if case .souffle = access, status != 200 {
            let error = SouffleAPIError(status: status, body: data)
            self = .failed(.souffle(error), apiMessage: error.rawValue)
        } else {
            self.init(status: status, data: data)
        }
    }

    public var error: AnthropicError? {
        if case .failed(let error, _) = self { return error }
        return nil
    }
}
