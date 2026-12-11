import Foundation
import SouffleCore

/// Transforme une capture terminée en texte collé : transcription → contrôle du champ → Claude → collage.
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
            guard !transcript.isEmpty else { return .nothingHeard }

            let context = await session.context.value
            guard await !isSecure(context) else {
                Log.dictation.notice("Secure field: nothing formatted or pasted")
                return .secureField
            }

            let formatter = ClaudeFormatter(apiKey: Credentials.get(.anthropic) ?? "", model: Preferences.formattingModel)
            let formatted = try await formatter.format(transcript: transcript, context: context)
            timeline.markFormatted()
            let text = Typography.fit(formatted, after: context.textBefore)

            await PasteInserter.insert(text)
            timeline.markPasted()
            let words = text.split(whereSeparator: { $0.isWhitespace }).count
            history.append(DictationRecord(date: Date(), appName: context.appName, words: words, latencyMs: timeline.afterReleaseMs))
            Log.dictation.info("Dictation pasted (\(words, privacy: .public) words) — \(timeline.summary, privacy: .public)")
            return .pasted(words: words)
        } catch {
            // Détail complet (cas et cause) dans les logs ; le contrôleur affiche le message court.
            Log.dictation.error("Dictation failed: \(String(describing: error), privacy: .public)")
            return .failed(error)
        }
    }

    /// Champ mot de passe au départ, saisie sécurisée maintenant, ou — si la lecture de départ a manqué de
    /// temps — champ sécurisé au moment de coller.
    private func isSecure(_ context: FocusedTextContext) async -> Bool {
        if context.isSecure || PasteInserter.isSecureInputActive { return true }
        guard context.readTimedOut else { return false }
        let recheck = await FocusedTextReader.focusedFieldIsSecure()
        if recheck == nil { Log.dictation.notice("Secure-field recheck timed out: pasting") }
        return recheck ?? false
    }
}
