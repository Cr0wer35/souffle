import Foundation

/// Requête à l'API Messages d'Anthropic : adresse, en-têtes et corps, sans réseau.
/// Partagée par la mise en forme des dictées, la correction en direct et les notes des réunions, pour qu'elles parlent à
/// l'API de la même façon.
public enum AnthropicRequest {
    /// Repli côté serveur quand le modèle refuse : Haiku n'en a pas.
    static let serverFallbackBeta = "server-side-fallback-2026-07-01"

    /// La requête prête à partir, par le relais de Souffle : il met lui-même la clé et la version de l'API.
    public static func urlRequest(access: ServiceAccess, api: SouffleAPIRequest, model: FormattingModel, body: Data,
                                  timeout: TimeInterval) throws(AnthropicError) -> URLRequest {
        guard case .souffle(let session) = access else { throw .souffle(.signedOut) }
        var request = api.urlRequest(.post, "v1/messages", session: session, body: body, timeout: timeout)
        if model.acceptsServerFallback {
            request.setValue(serverFallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }
        return request
    }

    /// Effort de réflexion demandé au modèle.
    public enum Effort: String, Sendable {
        /// Réécrire une dictée : court et rapide.
        case low
        /// Rédiger les notes d'une réunion.
        case medium
    }

    /// `disablesThinking` : à n'envoyer qu'aux modèles qui l'acceptent (`FormattingModel.allowsDisablingThinking`).
    /// `outputSchema` : schéma JSON imposé à la réponse (sortie structurée), placé dans `output_config.format`.
    /// `cachedContext` : ce qui précède `userMessage` et reviendra tel quel à la requête suivante ; Anthropic le garde
    /// cinq minutes et le relit à une fraction du prix. `streams` : la réponse arrive au fil de l'eau.
    public static func body(system: String, cachedContext: String? = nil, userMessage: String, model: FormattingModel, maxTokens: Int,
                            disablesThinking: Bool, effort: Effort = .low,
                            outputSchema: [String: Any]? = nil, streams: Bool = false) -> [String: Any] {
        var outputConfig: [String: Any] = ["effort": effort.rawValue]
        if let outputSchema { outputConfig["format"] = ["type": "json_schema", "schema": outputSchema] }
        var body: [String: Any] = [
            "model": model.rawValue,
            "max_tokens": min(maxTokens, model.maximumTokens),
            "output_config": outputConfig,
            "system": system,
            "messages": [["role": "user", "content": content(cachedContext: cachedContext, userMessage: userMessage)]],
        ]
        if streams { body["stream"] = true }
        if model.acceptsServerFallback { body["fallbacks"] = "default" }
        if disablesThinking { body["thinking"] = ["type": "disabled"] }
        return body
    }

    private static func content(cachedContext: String?, userMessage: String) -> Any {
        guard let cachedContext else { return userMessage }
        return [["type": "text", "text": cachedContext, "cache_control": ["type": "ephemeral"]],
                ["type": "text", "text": userMessage]]
    }
}
