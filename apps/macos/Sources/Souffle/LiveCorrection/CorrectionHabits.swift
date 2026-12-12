import Foundation
import SouffleCore

/// Ce que la correction en direct apprend de vos réactions, gardé sur ce Mac : les mots que vous laissez sans
/// correction (`CorrectionMemory`), les apps où tout est ignoré (`CorrectionStepBack`), et les mots que vous lui
/// demandez de ne plus corriger (ajoutés au dictionnaire).
@MainActor
final class CorrectionHabits {
    private var memory = CorrectionMemory(ignoredCounts: Preferences.liveCorrectionIgnoredWords)
    private var stepBack = CorrectionStepBack(steppedBack: Preferences.liveCorrectionSteppedBack)

    /// Retire de la réponse ce qu'il ne faut pas proposer : mots ignorés deux fois, mots du dictionnaire.
    func filter(_ reply: CorrectionReply?, for block: TextBlock) -> CorrectionReply? {
        reply.map { CorrectionFilter.apply($0, to: block, dictionary: Preferences.dictionary, memory: memory) }
    }

    /// Une suggestion vue puis laissée. Vrai si son app doit maintenant passer « Sur demande » (une fois par app).
    func ignored(_ suggestion: LiveCorrectionMachine.Suggestion, in bundleID: String?, at time: Double) -> Bool {
        memory.ignored(CorrectionSpan.spans(of: suggestion))
        Preferences.liveCorrectionIgnoredWords = memory.ignoredCounts
        guard let bundleID, stepBack.ignored(in: bundleID, at: time) else { return false }
        Preferences.liveCorrectionSteppedBack = stepBack.steppedBack
        var choices = Preferences.liveCorrectionAppChoices
        choices[bundleID.lowercased()] = .mode(.onDemand)
        Preferences.liveCorrectionAppChoices = choices
        return true
    }

    func accepted(_ suggestion: LiveCorrectionMachine.Suggestion, in bundleID: String?) {
        memory.accepted(CorrectionSpan.spans(of: suggestion))
        Preferences.liveCorrectionIgnoredWords = memory.ignoredCounts
        if let bundleID { stepBack.accepted(in: bundleID) }
    }

    /// « Ne plus corriger ce mot » : il rejoint le dictionnaire, que la correction ne touche jamais.
    func neverCorrect(_ word: String) {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, !Preferences.dictionary.contains(word) else { return }
        Preferences.dictionary.append(word)
    }
}
