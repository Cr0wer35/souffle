import Foundation
import SouffleCore

/// Met en forme la transcription brute avec Claude (API Messages, HTTP direct : pas de SDK Swift officiel).
struct ClaudeFormatter: Sendable {
    let access: ServiceAccess
    let model: FormattingModel

    func format(transcript: String, context: FocusedTextContext, style: AppStyle, tone: Tone?,
                dictionary: [String], snippetTriggers: [String]) async throws -> SelectionDictation.Reply {
        let message = DictationPrompt.message(transcript: transcript, field: context.promptField, style: style, tone: tone,
                                              dictionary: dictionary, snippetTriggers: snippetTriggers)
        guard context.selectionCanBeRewritten else {
            // Un refus n'est pas une erreur pour l'utilisateur : on colle la transcription brute.
            return .dictation(try await send(system: DictationPrompt.system(overSelection: false), userMessage: message) ?? transcript)
        }
        // Ici, si : la consigne elle-même serait collée à la place du texte sélectionné.
        let prompt = DictationPrompt.system(overSelection: true)
        guard let reply = try await send(system: prompt, userMessage: message).flatMap(SelectionDictation.Reply.init) else {
            throw FormattingError.declined
        }
        return reply
    }

    /// Mode commande (fn + ctrl) : la parole est une consigne. Avec une sélection, Claude la réécrit ;
    /// sans sélection, il écrit le texte demandé. Renvoie nil si Claude refuse : rien n'est collé.
    func command(instruction: String, context: FocusedTextContext, style: AppStyle, tone: Tone?,
                 dictionary: [String]) async throws -> String? {
        let message = DictationPrompt.commandMessage(instruction: instruction, field: context.promptField, style: style, tone: tone,
                                                     dictionary: dictionary)
        return try await send(system: DictationPrompt.command, userMessage: message)
    }

    /// Envoie la requête ; renvoie le texte de Claude, ou nil s'il a refusé ou n'a rien écrit.
    private func send(system: String, userMessage: String) async throws(FormattingError) -> String? {
        do {
            return try await AnthropicClient(access: access).send(
                system: system, userMessage: userMessage, model: model, maxTokens: 8000, timeout: .seconds(30),
                log: Log.dictation
            )
        } catch {
            throw .anthropic(error)
        }
    }
}

private extension FocusedTextContext {
    var promptField: DictationPrompt.Field {
        .init(appName: appName, bundleID: bundleID, before: textBefore, selected: selectedText, after: textAfter)
    }
}
