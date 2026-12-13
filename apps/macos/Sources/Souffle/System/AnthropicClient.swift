import Foundation
import os
import SouffleCore

/// Une requête à l'API Messages d'Anthropic (HTTP direct : pas de SDK Swift officiel), partagée par la mise en forme
/// des dictées, la correction en direct et les notes des réunions : chez Anthropic avec la clé de l'utilisateur, ou
/// relayée par le serveur de Souffle. Le corps, l'adresse et les en-têtes viennent d'`AnthropicRequest`.
struct AnthropicClient: Sendable {
    let access: ServiceAccess

    /// L'API a refusé une requête sans réflexion : on ne la coupe plus jusqu'au prochain lancement.
    private static let thinkingCannotBeDisabled = OSAllocatedUnfairLock(initialState: false)

    /// Renvoie le texte de Claude, ou nil s'il a refusé ou n'a rien écrit. Coupé par la limite de jetons, le texte est
    /// rendu tel quel ; sauf avec `outputSchemaJSON` (sortie structurée), où un JSON coupé ne vaut rien : nil.
    /// `outputSchemaJSON` est une chaîne pour rester `Sendable`.
    func send(system: String, userMessage: String, model: FormattingModel, maxTokens: Int, timeout: Duration,
              effort: AnthropicRequest.Effort = .low, outputSchemaJSON: String? = nil,
              log: Logger) async throws(AnthropicError) -> String? {
        let disablesThinking = AnthropicThinking.disablesThinking(
            model: model, refusedBefore: Self.thinkingCannotBeDisabled.withLock { $0 }
        )
        let request = Request(system: system, userMessage: userMessage, model: model, maxTokens: maxTokens,
                              timeout: timeout, effort: effort, outputSchemaJSON: outputSchemaJSON, log: log)
        do {
            return try await send(request, disablesThinking: disablesThinking)
        } catch where AnthropicThinking.retriesWithThinking(after: error, disabledThinking: disablesThinking) {
            log.error("Thinking cannot be disabled for this model, retrying with it")
            Self.thinkingCannotBeDisabled.withLock { $0 = true }
            return try await send(request, disablesThinking: false)
        }
    }

    private struct Request {
        let system: String
        let userMessage: String
        let model: FormattingModel
        let maxTokens: Int
        let timeout: Duration
        let effort: AnthropicRequest.Effort
        let outputSchemaJSON: String?
        let log: Logger
    }

    private func send(_ request: Request, disablesThinking: Bool) async throws(AnthropicError) -> String? {
        let urlRequest = try makeURLRequest(request, disablesThinking: disablesThinking)
        let started = ContinuousClock.now

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch let error as URLError {
            throw AnthropicError(error, access: access)
        } catch {
            // URLSession ne lève que des URLError ; le typage exige quand même un cas.
            throw AnthropicError(URLError(.unknown), access: access)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // L'aller-retour entier, temps d'Anthropic compris : le coût du relais est l'écart entre les deux mesures.
        request.log.info("Claude answered, \(access.roundTripName, privacy: .public)=\(started.elapsedMilliseconds, privacy: .public)")
        switch AnthropicResponse(status: status, data: data, access: access) {
        case .text(let text):
            return text
        case .cutOff(let text):
            guard request.outputSchemaJSON == nil else {
                request.log.error("Claude ran out of tokens, structured reply dropped")
                return nil
            }
            return text.isEmpty ? nil : text
        case .empty:
            return nil
        case .refused:
            request.log.notice("Claude declined the request")
            return nil
        case .failed(let error, let message):
            request.log.error("Claude request failed, HTTP \(status, privacy: .public): \(message, privacy: .public)")
            throw error
        }
    }

    /// Le schéma fourni en texte, en dictionnaire pour le corps. Illisible, c'est une erreur de l'appelant : dite dans
    /// les journaux, la requête part sans lui.
    private func outputSchema(_ request: Request) -> [String: Any]? {
        guard let json = request.outputSchemaJSON else { return nil }
        guard let schema = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else {
            request.log.fault("Output schema is not a JSON object, sent without it")
            return nil
        }
        return schema
    }

    private func makeURLRequest(_ request: Request, disablesThinking: Bool) throws(AnthropicError) -> URLRequest {
        // Chaînes, nombres et dictionnaires seulement : l'encodage JSON ne peut pas échouer.
        let body = try? JSONSerialization.data(withJSONObject: AnthropicRequest.body(
            system: request.system, userMessage: request.userMessage, model: request.model,
            maxTokens: request.maxTokens, disablesThinking: disablesThinking, effort: request.effort,
            outputSchema: outputSchema(request)
        ))
        return try AnthropicRequest.urlRequest(access: access, api: SouffleServer.api, model: request.model,
                                               body: body ?? Data(), timeout: request.timeout / .seconds(1))
    }
}

private extension ServiceAccess {
    var roundTripName: String {
        if case .souffle = self { return "relay_ms" }
        return "direct_ms"
    }
}
