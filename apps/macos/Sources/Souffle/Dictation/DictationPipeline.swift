import Foundation
import SouffleCore

/// Transforme une capture terminée en texte collé :
/// transcription → contrôle du champ → commandes vocales → Claude (selon le style de l'app) → collage.
/// Ne touche pas à l'interface : renvoie un résultat que le contrôleur affiche.
@MainActor
struct DictationPipeline {
    enum Outcome {
        case pasted(words: Int)
        case nothingHeard
        case secureField
        case failed(Error)
    }

    let history: HistoryStore
    let progress: ProgressStore

    func process(_ session: DictationSession) async -> Outcome {
        var timeline = session.timeline
        do {
            let heard = try await session.transcription.value.trimmingCharacters(in: .whitespacesAndNewlines)
            let transcript = CutOffWord.trimmed(heard)
            timeline.markTranscribed()
            guard !transcript.isEmpty else {
                Log.dictation.notice("Nothing heard — \(timeline.summary, privacy: .public)")
                return .nothingHeard
            }

            let context = await session.context.value
            guard await !SecureFieldGuard.isSecure(context) else {
                Log.dictation.notice("Secure field: nothing formatted or pasted")
                return .secureField
            }

            let text = session.isCommand
                ? try await command(transcript, context: context)
                : try await dictation(transcript, context: context)
            timeline.markFormatted()

            await PasteInserter.insert(text, keepingInClipboard: Preferences.keepsDictationInClipboard)
            timeline.markPasted()
            let words = text.split(whereSeparator: { $0.isWhitespace }).count
            // Les Insights comptent les mots dits, pas ceux collés (texte écrit par Claude, snippets).
            let spokenWords = transcript.split(whereSeparator: { $0.isWhitespace }).count
            history.append(DictationRecord(date: Date(), appName: context.appName, words: spokenWords,
                                           latencyMs: timeline.afterReleaseMs, speakingMs: timeline.speakingMs, text: text))
            // Après le collage : le jeu ne retarde jamais le texte.
            progress.record(words: spokenWords, appName: context.appName, style: AppStyle.forApp(bundleID: context.bundleID))
            Log.dictation.info("Dictation pasted (\(words, privacy: .public) words) — \(timeline.summary, privacy: .public)")
            return .pasted(words: words)
        } catch {
            // Détail complet (cas et cause) dans les logs ; le contrôleur affiche le message court.
            Log.dictation.error("Dictation failed: \(String(describing: error), privacy: .public)")
            return .failed(error)
        }
    }

    /// Dictée : commandes vocales, mise en forme par Claude au style de l'app (sauf si l'utilisateur l'a coupée),
    /// snippets, raccord avec le texte avant le curseur.
    private func dictation(_ transcript: String, context: FocusedTextContext) async throws -> String {
        let spoken = SpokenCommands.apply(transcript)
        var formatted = spoken
        if Preferences.formatsWithClaude {
            let style = AppStyle.forApp(bundleID: context.bundleID)
            let claude = try await formatter.format(
                transcript: spoken,
                context: context,
                style: style,
                tone: style.toneFamily.map(Preferences.tone(for:)),
                dictionary: Preferences.dictionary,
                snippetTriggers: Preferences.snippets.map(\.trigger)
            )
            formatted = SpokenCommands.restoringEdgeBreaks(of: spoken, in: claude)
        }
        // Raccord d'abord, snippets ensuite : le texte d'un snippet est collé tel quel, majuscules comprises.
        return SnippetExpander.expand(Typography.fit(formatted, after: context.textBefore), with: Preferences.snippets)
    }

    /// Mode commande : Claude applique la consigne à la sélection, qui est remplacée au collage ;
    /// sans sélection, il écrit le texte demandé au curseur.
    private func command(_ instruction: String, context original: FocusedTextContext) async throws -> String {
        var context = original
        // L'app n'a rien exposé du champ (ni texte ni sélection) : la sélection se lit par une copie.
        // Quand le champ est lisible et la sélection vide, il n'y a vraiment rien de sélectionné.
        if context.selectedText.isEmpty, context.textBefore.isEmpty, context.textAfter.isEmpty,
           !AppStyle.copiesLineWithoutSelection(bundleID: context.bundleID) {
            context.selectedText = await PasteInserter.copySelection()
        }
        let style = AppStyle.forApp(bundleID: context.bundleID)
        guard let result = try await formatter.command(
            instruction: instruction,
            context: context,
            style: style,
            tone: style.toneFamily.map(Preferences.tone(for:)),
            dictionary: Preferences.dictionary
        ) else { throw FormattingError.declined }
        return context.selectedText.isEmpty ? Typography.fit(result, after: context.textBefore) : result
    }

    private var formatter: ClaudeFormatter {
        ClaudeFormatter(apiKey: Credentials.get(.anthropic) ?? "", model: Preferences.formattingModel)
    }
}
