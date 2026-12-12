import Foundation
import os
import SouffleCore

/// Un appel à l'API Messages d'Anthropic (HTTP direct : pas de SDK Swift officiel), partagé par la mise en forme
/// des dictées et les notes de réunion : en-têtes, repli côté serveur, refus, réflexion qu'on ne peut pas couper,
/// erreurs HTTP traduites en `FormattingError`.
struct AnthropicMessagesClient: Sendable {
    let apiKey: String
    /// Où vont les échecs : la catégorie de l'appelant (dictée, réunions). Jamais le texte envoyé ni reçu.
    let log: Logger

    /// L'API a refusé une requête sans réflexion : on ne la coupe plus jusqu'au prochain lancement.
    private static let thinkingCannotBeDisabled = OSAllocatedUnfairLock(initialState: false)

    /// Renvoie le texte de Claude, ou nil s'il a refusé ou n'a rien écrit. `outputSchemaJSON` : schéma JSON imposé à
    /// la réponse (sortie structurée) ; une réponse coupée par `max_tokens` ne le respecte plus et vaut nil.
    func send(system: String, user: String, model: FormattingModel, effort: AnthropicRequest.Effort = .low,
              maxTokens: Int, timeout: TimeInterval, outputSchemaJSON: String? = nil) async throws -> String? {
        let schema = try outputSchemaJSON.map(Self.schema)
        let disablesThinking = model.allowsDisablingThinking && !Self.thinkingCannotBeDisabled.withLock { $0 }
        let body = { (disablesThinking: Bool) in
            AnthropicRequest.body(system: system, userMessage: user, model: model, maxTokens: maxTokens,
                                  disablesThinking: disablesThinking, effort: effort, outputSchema: schema)
        }
        do {
            return try await send(body(disablesThinking), model: model, timeout: timeout, structured: schema != nil)
        } catch let error as FormattingError where disablesThinking && error.mentionsThinking {
            // Filet de sécurité : un réglage refusé par l'API ne doit jamais bloquer la dictée.
            log.error("Thinking cannot be disabled for this model, retrying with it")
            Self.thinkingCannotBeDisabled.withLock { $0 = true }
            return try await send(body(false), model: model, timeout: timeout, structured: schema != nil)
        }
    }

    private func send(_ body: [String: Any], model: FormattingModel, timeout: TimeInterval,
                      structured: Bool) async throws -> String? {
        guard !apiKey.isEmpty else { throw FormattingError.missingAPIKey }

        var request = URLRequest(url: AnthropicRequest.url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        for (field, value) in AnthropicRequest.headers(apiKey: apiKey, model: model) {
            request.setValue(value, forHTTPHeaderField: field)
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

        guard status == 200 else {
            let message = (object["error"] as? [String: Any])?["message"] as? String ?? ""
            log.error("Claude request failed, HTTP \(status, privacy: .public): \(message, privacy: .public)")
            throw FormattingError(status: status, message: message)
        }
        switch object["stop_reason"] as? String {
        case "refusal":
            log.notice("Claude declined the request")
            return nil
        case "max_tokens" where structured:
            log.error("Claude ran out of tokens before the end of a structured answer")
            return nil
        default:
            break
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func schema(_ json: String) throws -> [String: Any] {
        guard let schema = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
            throw CocoaError(.propertyListReadCorrupt)
        }
        return schema
    }
}
