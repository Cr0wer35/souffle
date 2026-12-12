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
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]

        guard status == 200 else {
            let message = (object["error"] as? [String: Any])?["message"] as? String ?? ""
            request.log.error("Claude request failed, HTTP \(status, privacy: .public): \(message, privacy: .public)")
            throw AnthropicError(status: status, message: message)
        }
        if object["stop_reason"] as? String == "refusal" {
            request.log.notice("Claude declined the request")
            return nil
        }
        let blocks = object["content"] as? [[String: Any]] ?? []
        let text = blocks
            .filter { $0["type"] as? String == "text" }
            .compactMap { $0["text"] as? String }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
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

/// Pourquoi une requête à Claude a échoué. Le message vu par l'utilisateur est choisi par chaque usage.
enum AnthropicError: Error {
    case missingAPIKey
    case keyRejected
    case noCredit
    case overloaded
    /// Pas de réseau (ou requête coupée) ; l'erreur système est gardée pour son message.
    case offline(URLError)
    case timeout(URLError)
    case server(status: Int)
    case invalidRequest(message: String)

    init(status: Int, message: String) {
        switch status {
        case 400 where message.localizedCaseInsensitiveContains("thinking"): self = .invalidRequest(message: message)
        case 401, 403: self = .keyRejected
        case 400 where message.localizedCaseInsensitiveContains("credit"): self = .noCredit
        case 429, 529: self = .overloaded
        default: self = .server(status: status)
        }
    }

    init(_ error: URLError) {
        self = error.code == .timedOut ? .timeout(error) : .offline(error)
    }

    /// Requête refusée à cause du réglage de réflexion.
    var mentionsThinking: Bool {
        if case .invalidRequest = self { return true }
        return false
    }
}
