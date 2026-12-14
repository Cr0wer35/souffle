import Foundation

/// Requête à l'API Messages d'Anthropic : adresse, en-têtes et corps, sans réseau.
/// Partagée par la mise en forme des dictées, la correction en direct et les notes des réunions, pour qu'elles parlent à
/// l'API de la même façon.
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

    /// La requête prête à partir : chez Anthropic avec la clé de l'utilisateur, ou par le relais de Souffle avec sa
    /// session (le relais met lui-même la clé et la version de l'API).
    public static func urlRequest(access: ServiceAccess, api: SouffleAPIRequest, model: FormattingModel, body: Data,
                                  timeout: TimeInterval) throws(AnthropicError) -> URLRequest {
        switch access {
        case .ownKeys(_, let apiKey):
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.timeoutInterval = timeout
            request.httpBody = body
            for (field, value) in headers(apiKey: apiKey, model: model) {
                request.setValue(value, forHTTPHeaderField: field)
            }
            return request
        case .souffle(let session):
            var request = api.urlRequest(.post, "v1/messages", session: session, body: body, timeout: timeout)
            if model.acceptsServerFallback {
                request.setValue(serverFallbackBeta, forHTTPHeaderField: "anthropic-beta")
            }
            return request
        case .missing:
            throw .souffle(.signedOut)
        }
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
