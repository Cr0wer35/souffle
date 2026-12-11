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

    func process(_ session: DictationSession) async -> Outcome {
        var timeline = session.timeline
        do {
            let transcript = try await session.transcription.value.trimmingCharacters(in: .whitespacesAndNewlines)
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

            let formatted = try await format(SpokenCommands.apply(transcript), context: context)
            timeline.markFormatted()
            let expanded = SnippetExpander.expand(formatted, with: Preferences.snippets)
            let text = Typography.fit(expanded, after: context.textBefore)

            await PasteInserter.insert(text)
            timeline.markPasted()
            let words = text.split(whereSeparator: { $0.isWhitespace }).count
            history.append(DictationRecord(date: Date(), appName: context.appName, words: words,
                                           latencyMs: timeline.afterReleaseMs, speakingMs: timeline.speakingMs, text: text))
            Log.dictation.info("Dictation pasted (\(words, privacy: .public) words) — \(timeline.summary, privacy: .public)")
            return .pasted(words: words)
        } catch {
            // Détail complet (cas et cause) dans les logs ; le contrôleur affiche le message court.
            Log.dictation.error("Dictation failed: \(String(describing: error), privacy: .public)")
            return .failed(error)
        }
    }

    /// Mise en forme par Claude, au style de l'app ; sans elle, la transcription telle quelle.
    private func format(_ transcript: String, context: FocusedTextContext) async throws -> String {
        guard Preferences.formatsWithClaude else { return transcript }
        let formatter = ClaudeFormatter(apiKey: Credentials.get(.anthropic) ?? "", model: Preferences.formattingModel)
        let style = AppStyle.forApp(bundleID: context.bundleID)
        return try await formatter.format(
            transcript: transcript,
            context: context,
            style: style,
            tone: style.toneFamily.map(Preferences.tone(for:)),
            dictionary: Preferences.dictionary,
            snippetTriggers: Preferences.snippets.map(\.trigger)
        )
    }
}
