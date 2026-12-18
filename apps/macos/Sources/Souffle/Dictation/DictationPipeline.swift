import Foundation
import SouffleCore

/// Transforme une capture terminée en texte collé :
/// transcription → contrôle du champ → commandes vocales → Claude (selon le style de l'app) → collage.
/// Ne touche pas à l'interface : renvoie un résultat que le contrôleur affiche.
@MainActor
struct DictationPipeline {
    enum Outcome {
        /// `unformatted` : pourquoi le texte a été collé sans sa mise en forme ; nil quand tout s'est bien passé.
        /// `counted` : ce que la dictée ajoute à la progression, une fois la coche montrée.
        case pasted(words: Int, unformatted: SouffleAPIError? = nil, counted: Counted)
        case nothingHeard
        case secureField
        case failed(Error)
    }

    /// Une dictée pour la progression : les mots dits, l'app et son style.
    struct Counted {
        let words: Int
        let appName: String?
        let style: AppStyle
    }

    let history: HistoryStore
    /// Le texte qui vient d'être collé, pour que la correction en direct sache qu'il n'a pas été tapé.
    var onPasted: (String) -> Void = { _ in }
    /// Un texte sélectionné vient d'être réécrit à la voix.
    var onRewritten: () -> Void = {}

    /// Ce qui sera collé. `refusal` : pourquoi le texte n'est pas mis en forme.
    private struct Written {
        let text: String
        var refusal: SouffleAPIError?
        var isRewrite = false
    }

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

            let written = session.isCommand
                ? try await command(transcript, context: context)
                : try await dictation(transcript, context: context)
            let text = written.text
            timeline.markFormatted()

            await PasteInserter.insert(text, keepingInClipboard: Preferences.keepsDictationInClipboard)
            timeline.markPasted()
            onPasted(text)
            let words = text.split(whereSeparator: { $0.isWhitespace }).count
            // Les Insights comptent les mots dits, pas ceux collés (texte écrit par Claude, snippets).
            let spokenWords = transcript.split(whereSeparator: { $0.isWhitespace }).count
            history.append(DictationRecord(date: Date(), appName: context.appName, words: spokenWords,
                                           latencyMs: timeline.afterReleaseMs, speakingMs: timeline.speakingMs, text: text, heard: transcript))
            if written.isRewrite { onRewritten() }
            Log.dictation.info("Dictation pasted (\(words, privacy: .public) words) — \(timeline.summary, privacy: .public)")
            let counted = Counted(words: spokenWords, appName: context.appName, style: AppStyle.forApp(bundleID: context.bundleID))
            return .pasted(words: words, unformatted: written.refusal, counted: counted)
        } catch {
            // Détail complet (cas et cause) dans les logs ; le contrôleur affiche le message court.
            Log.dictation.error("Dictation failed: \(String(describing: error), privacy: .public)")
            return .failed(error)
        }
    }

    /// Dictée : commandes vocales, mise en forme par Claude au style de l'app (sauf si l'utilisateur l'a coupée),
    /// snippets, raccord avec le texte avant le curseur. Sur un texte sélectionné, une consigne le réécrit. Refusée par le serveur de Souffle (budget du jour, essai, panne),
    /// la mise en forme est sautée : le texte, déjà transcrit, est collé comme il a été dit plutôt que perdu ;
    /// une consigne dite sur une sélection, elle, ne colle rien : elle effacerait le texte à réécrire.
    private func dictation(_ transcript: String, context original: FocusedTextContext) async throws -> Written {
        let spoken = SpokenCommands.apply(transcript)
        let context = await withHiddenSelection(original, transcript: transcript)
        var formatted = spoken
        var refusal: SouffleAPIError?
        if Preferences.formatsWithClaude {
            let style = AppStyle.forApp(bundleID: context.bundleID)
            do {
                let reply = try await formatter.format(
                    transcript: spoken,
                    context: context,
                    style: style,
                    tone: style.toneFamily.map(Preferences.tone(for:)),
                    dictionary: Preferences.dictionary,
                    snippetTriggers: Preferences.snippets.map(\.trigger)
                )
                switch reply {
                case .rewrite(let rewritten):
                    // La réponse est toute la sélection réécrite : ni raccord, ni snippets.
                    Log.dictation.info("Selection rewritten")
                    return Written(text: rewritten, isRewrite: true)
                case .dictation(let claude):
                    formatted = SpokenCommands.restoringEdgeBreaks(of: spoken, in: claude)
                }
            } catch {
                guard let refused = SouffleAPIError(in: error),
                      SelectionDictation.pastesAsSpoken(spoken, over: context.selectionCanBeRewritten) else { throw error }
                Log.dictation.error("Formatting refused, pasted as spoken: \(refused.rawValue, privacy: .public)")
                refusal = refused
            }
        }
        // Raccord d'abord, snippets ensuite : le texte d'un snippet est collé tel quel, majuscules comprises.
        let text = SnippetExpander.expand(Typography.fit(formatted, after: context.textBefore), with: Preferences.snippets)
        return Written(text: text, refusal: refusal)
    }

    /// Mode commande : Claude applique la consigne à la sélection, qui est remplacée au collage ;
    /// sans sélection, il écrit le texte demandé au curseur.
    private func command(_ instruction: String, context original: FocusedTextContext) async throws -> Written {
        var context = original
        if hidesSelection(context) { context.selectedText = await PasteInserter.copySelection() }
        let style = AppStyle.forApp(bundleID: context.bundleID)
        guard let result = try await formatter.command(
            instruction: instruction,
            context: context,
            style: style,
            tone: style.toneFamily.map(Preferences.tone(for:)),
            dictionary: Preferences.dictionary
        ) else { throw FormattingError.declined }
        return context.selectedText.isEmpty
            ? Written(text: Typography.fit(result, after: context.textBefore))
            : Written(text: result, isRewrite: true)
    }

    /// « Améliore ce texte » dicté sans ctrl, dans une app qui ne montre pas son champ.
    private func withHiddenSelection(_ original: FocusedTextContext, transcript: String) async -> FocusedTextContext {
        guard Preferences.formatsWithClaude, hidesSelection(original), SelectionDictation.soundsLikeInstruction(transcript),
              !AppCategory.matches(original.bundleID, AppCategory.terminals) else { return original }
        var context = original
        context.selectedText = await PasteInserter.copySelection()
        context.selectionCanBeRewritten = SelectionDictation.applies(
            selectedText: context.selectedText, bundleID: context.bundleID, isWeb: false)
        return context
    }

    /// L'app n'a rien exposé du champ (ni texte ni sélection) : la sélection se lit par une copie.
    /// Quand le champ est lisible et la sélection vide, il n'y a vraiment rien de sélectionné.
    private func hidesSelection(_ context: FocusedTextContext) -> Bool {
        context.selectedText.isEmpty && context.textBefore.isEmpty && context.textAfter.isEmpty
            && !AppStyle.copiesLineWithoutSelection(bundleID: context.bundleID)
    }

    private var formatter: ClaudeFormatter {
        ClaudeFormatter(access: Credentials.access, model: Preferences.formattingModel)
    }
}
