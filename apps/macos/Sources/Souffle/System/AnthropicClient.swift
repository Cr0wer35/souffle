import Foundation
import os
import SouffleCore

/// Une requête à l'API Messages d'Anthropic (HTTP direct : pas de SDK Swift officiel), partagée par la mise en forme
/// des dictées, la correction en direct et les notes des réunions, relayée par le serveur de Souffle. Le corps, l'adresse et
/// les en-têtes viennent d'`AnthropicRequest`.
struct AnthropicClient: Sendable {
    let access: ServiceAccess

    /// Renvoie le texte de Claude, ou nil s'il a refusé ou n'a rien écrit. Coupé par la limite de jetons, le texte est
    /// rendu tel quel ; sauf avec `outputSchemaJSON` (sortie structurée), où un JSON coupé ne vaut rien : nil.
    /// `outputSchemaJSON` est une chaîne pour rester `Sendable`.
    func send(system: String, userMessage: String, model: FormattingModel, maxTokens: Int, timeout: Duration,
              effort: AnthropicRequest.Effort = .low, outputSchemaJSON: String? = nil,
              log: Logger) async throws(AnthropicError) -> String? {
        try await send(Request(system: system, userMessage: userMessage, model: model, maxTokens: maxTokens,
                               timeout: timeout, effort: effort, outputSchemaJSON: outputSchemaJSON, log: log))
    }

    struct Request: Sendable {
        let system: String
        /// Ce qui précède la question et reviendra tel quel (`AnthropicRequest.body`).
        var cachedContext: String?
        let userMessage: String
        let model: FormattingModel
        let maxTokens: Int
        let timeout: Duration
        var effort = AnthropicRequest.Effort.low
        var outputSchemaJSON: String?
        let log: Logger
    }

    /// La réponse au fil de l'eau. Une erreur peut arriver après les premiers mots : ceux déjà reçus restent valables.
    func stream(_ request: Request, onText: @escaping @MainActor (String) -> Void) async throws(AnthropicError) -> AnthropicStream.End {
        let urlRequest = try makeURLRequest(request, streams: true)
        let started = ContinuousClock.now
        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: urlRequest)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                var body = Data()
                for try await byte in bytes { body.append(byte) }
                throw Self.failure(SouffleAPIError(status: status, body: body), status: status, log: request.log)
            }
            var reader = AnthropicStream()
            var hasText = false
            for try await byte in bytes {
                switch reader.read(byte) {
                case nil: break
                case .text(let text):
                    if !hasText {
                        hasText = true
                        request.log.info("Claude started answering, relay_ms=\(started.elapsedMilliseconds, privacy: .public)")
                    }
                    await onText(text)
                case .ended(let end): return end
                case .failed(let error, let message):
                    request.log.error("Claude stopped answering: \(message, privacy: .public)")
                    throw error
                }
            }
            throw URLError(.networkConnectionLost)
        } catch let error as AnthropicError {
            throw error
        } catch {
            throw AnthropicError(error as? URLError ?? URLError(.unknown))
        }
    }

    private func send(_ request: Request) async throws(AnthropicError) -> String? {
        let urlRequest = try makeURLRequest(request)
        let started = ContinuousClock.now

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
        // L'aller-retour entier, temps d'Anthropic compris.
        request.log.info("Claude answered, relay_ms=\(started.elapsedMilliseconds, privacy: .public)")
        switch AnthropicResponse(status: status, data: data) {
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
        case .failed(let error):
            throw Self.failure(error, status: status, log: request.log)
        }
    }

    private static func failure(_ error: SouffleAPIError, status: Int, log: Logger) -> AnthropicError {
        log.error("Claude request failed, HTTP \(status, privacy: .public): \(error.rawValue, privacy: .public)")
        return .souffle(error)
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

    private func makeURLRequest(_ request: Request, streams: Bool = false) throws(AnthropicError) -> URLRequest {
        // Chaînes, nombres et dictionnaires seulement : l'encodage JSON ne peut pas échouer.
        let body = try? JSONSerialization.data(withJSONObject: AnthropicRequest.body(
            system: request.system, cachedContext: request.cachedContext, userMessage: request.userMessage, model: request.model,
            maxTokens: request.maxTokens, disablesThinking: request.model.allowsDisablingThinking, effort: request.effort,
            outputSchema: outputSchema(request), streams: streams
        ))
        return try AnthropicRequest.urlRequest(access: access, api: SouffleServer.api, model: request.model,
                                               body: body ?? Data(), timeout: request.timeout / .seconds(1))
    }
}
