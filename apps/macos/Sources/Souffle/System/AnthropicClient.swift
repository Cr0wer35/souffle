import Foundation
import os
import SouffleCore

/// Une requête à l'API Messages d'Anthropic (HTTP direct : pas de SDK Swift officiel), partagée par la mise en forme
/// des dictées et la correction en direct. Le corps et les en-têtes viennent d'`AnthropicRequest`.
struct AnthropicClient: Sendable {
    let apiKey: String

    /// L'API a refusé une requête sans réflexion : on ne la coupe plus jusqu'au prochain lancement.
    private static let thinkingCannotBeDisabled = OSAllocatedUnfairLock(initialState: false)

    /// Renvoie le texte de Claude, ou nil s'il a refusé ou n'a rien écrit.
    func send(system: String, userMessage: String, model: FormattingModel, maxTokens: Int, timeout: Duration,
              log: Logger) async throws(AnthropicError) -> String? {
        let disablesThinking = model.allowsDisablingThinking && !Self.thinkingCannotBeDisabled.withLock { $0 }
        let request = Request(system: system, userMessage: userMessage, model: model, maxTokens: maxTokens,
                              timeout: timeout, log: log)
        do {
            return try await send(request, disablesThinking: disablesThinking)
        } catch where disablesThinking && error.mentionsThinking {
            // Filet de sécurité : un réglage refusé par l'API ne doit jamais bloquer la requête.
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
        let log: Logger
    }

    private func send(_ request: Request, disablesThinking: Bool) async throws(AnthropicError) -> String? {
        guard !apiKey.isEmpty else { throw .missingAPIKey }
        let urlRequest = makeURLRequest(request, disablesThinking: disablesThinking)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: urlRequest)
        } catch let error as URLError {
            throw AnthropicError(error)
        } catch {
            // URLSession ne lève que des URLError ; le typage exige quand même un cas.
            throw AnthropicError(URLError(.unknown))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch AnthropicResponse(status: status, data: data) {
        case .text(let text):
            return text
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

    private func makeURLRequest(_ request: Request, disablesThinking: Bool) -> URLRequest {
        var urlRequest = URLRequest(url: AnthropicRequest.url)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = Double(request.timeout.components.seconds)
            + Double(request.timeout.components.attoseconds) / 1e18
        for (field, value) in AnthropicRequest.headers(apiKey: apiKey, model: request.model) {
            urlRequest.setValue(value, forHTTPHeaderField: field)
        }
        // Chaînes, nombres et dictionnaires seulement : l'encodage JSON ne peut pas échouer.
        urlRequest.httpBody = try? JSONSerialization.data(withJSONObject: AnthropicRequest.body(
            system: request.system, userMessage: request.userMessage, model: request.model,
            maxTokens: request.maxTokens, disablesThinking: disablesThinking
        ))
        return urlRequest
    }
}
