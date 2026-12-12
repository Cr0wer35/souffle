import Foundation

/// Requête à l'API Messages d'Anthropic : adresse, en-têtes et corps, sans réseau.
/// Partagée par la mise en forme des dictées et la correction en direct, pour qu'elles parlent à l'API de la même façon.
public enum AnthropicRequest {
    public static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let version = "2026-10-21"
    /// Repli côté serveur quand le modèle refuse : seul Opus l'accepte.
    static let serverFallbackBeta = "server-side-fallback-2026-07-01"

    public static func headers(apiKey: String, model: FormattingModel) -> [String: String] {
        var headers = [
            "content-type": "application/json",
            "x-api-key": apiKey,
            "anthropic-version": version,
        ]
        if model.acceptsServerFallback {
            headers["anthropic-beta"] = serverFallbackBeta
        }
        return headers
    }

    /// `disablesThinking` : à n'envoyer qu'aux modèles qui l'acceptent (`FormattingModel.allowsDisablingThinking`).
    public static func body(system: String, userMessage: String, model: FormattingModel, maxTokens: Int,
                            disablesThinking: Bool) -> [String: Any] {
        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": maxTokens,
            "output_config": ["effort": "low"],
            "system": system,
            "messages": [["role": "user", "content": userMessage]],
        ]
        if model.acceptsServerFallback { body["fallbacks"] = "default" }
        if disablesThinking { body["thinking"] = ["type": "disabled"] }
        return body
    }
}
