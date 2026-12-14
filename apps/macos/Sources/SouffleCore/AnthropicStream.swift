import Foundation

/// La réponse de l'API Messages d'Anthropic reçue au fil de l'eau (`"stream": true`), octet par octet, sans réseau :
/// les morceaux de texte, puis la fin. Les événements inconnus, la réflexion et les « ping » sont ignorés : l'API en
/// ajoute sans prévenir.
public struct AnthropicStream {
    public enum End: Equatable, Sendable {
        case complete
        /// La limite de jetons a coupé la réponse.
        case cutOff
        /// Claude a refusé, parfois après avoir commencé : ce qui est déjà écrit ne vaut rien.
        case refused
    }

    public enum Event: Equatable, Sendable {
        case text(String)
        case ended(End)
        /// L'API a échoué en cours de route, après un statut 200.
        case failed(AnthropicError, apiMessage: String)
    }

    private var line: [UInt8] = []
    private var stopReason: String?

    public init() {}

    /// L'événement que cet octet termine. Les lignes sont coupées ici, sur les seuls retours à la ligne :
    /// `AsyncBytes.lines` coupe aussi sur des séparateurs Unicode permis dans le JSON, au milieu d'un événement.
    public mutating func read(_ byte: UInt8) -> Event? {
        guard byte == UInt8(ascii: "\n") else {
            line.append(byte)
            return nil
        }
        defer { line.removeAll(keepingCapacity: true) }
        let prefix = Array("data:".utf8)
        guard line.starts(with: prefix),
              let event = (try? JSONSerialization.jsonObject(with: Data(line.dropFirst(prefix.count)))) as? [String: Any] else {
            return nil
        }
        return read(event)
    }

    private mutating func read(_ event: [String: Any]) -> Event? {
        switch event["type"] as? String {
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String, !text.isEmpty else { return nil }
            return .text(text)
        case "message_delta":
            stopReason = (event["delta"] as? [String: Any])?["stop_reason"] as? String ?? stopReason
            return nil
        case "message_stop":
            return switch stopReason {
            case "max_tokens": .ended(.cutOff)
            case "refusal": .ended(.refused)
            default: .ended(.complete)
            }
        case "error":
            let error = event["error"] as? [String: Any]
            return .failed(AnthropicError(streamedType: error?["type"] as? String ?? ""),
                           apiMessage: error?["message"] as? String ?? "")
        default:
            return nil
        }
    }
}

private extension AnthropicError {
    /// Une erreur arrivée dans le flux : son type remplace le statut HTTP, déjà parti.
    init(streamedType type: String) {
        self = switch type {
        case "overloaded_error", "rate_limit_error": .overloaded
        case "authentication_error", "permission_error": .keyRejected
        default: .server(status: 500)
        }
    }
}
