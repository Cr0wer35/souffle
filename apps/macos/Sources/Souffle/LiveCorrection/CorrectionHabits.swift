import Foundation
import SouffleCore

/// Ce que la correction en direct apprend de vos réactions, gardé sur ce Mac : les mots que vous laissez sans
/// correction et les « Mots à laisser tels quels » (`LearnedWords`, relus à chaque fois : effacer l'historique les
/// efface aussi), et les apps où tout est ignoré (`CorrectionStepBack`).
@MainActor
final class CorrectionHabits {
    private let learned = LearnedWords()
    private var stepBack = CorrectionStepBack(steppedBack: Preferences.liveCorrectionSteppedBack)

    /// Retire de la réponse ce qu'il ne faut pas proposer : mots ignorés deux fois, mots du dictionnaire, mots à laisser
    /// tels quels.
    func filter(_ reply: CorrectionReply?, for block: TextBlock) -> CorrectionReply? {
        let untouched = Preferences.dictionary + learned.kept
        let memory = learned.memory
        return reply.map { CorrectionFilter.apply($0, to: block, dictionary: untouched, memory: memory) }
    }

    /// Une suggestion vue puis laissée. Vrai si son app doit maintenant passer « Sur demande » (une fois par app).
    func ignored(_ suggestion: LiveCorrectionMachine.Suggestion, in bundleID: String?, at time: Double) -> Bool {
        var memory = learned.memory
        memory.ignored(CorrectionSpan.spans(of: suggestion))
        learned.save(memory)
        guard let bundleID, stepBack.ignored(in: bundleID, at: time) else { return false }
        Preferences.liveCorrectionSteppedBack = stepBack.steppedBack
        var choices = Preferences.liveCorrectionAppChoices
        choices[bundleID.lowercased()] = .mode(.onDemand)
        Preferences.liveCorrectionAppChoices = choices
        return true
    }

    func accepted(_ suggestion: LiveCorrectionMachine.Suggestion, in bundleID: String?) {
        var memory = learned.memory
        memory.accepted(CorrectionSpan.spans(of: suggestion))
        learned.save(memory)
        if let bundleID { stepBack.accepted(in: bundleID) }
    }

    /// « Ne plus corriger ce mot » : il rejoint les mots à laisser tels quels, sur ce Mac. Jamais le dictionnaire,
    /// envoyé et facturé à chaque dictée.
    func neverCorrect(_ word: String) {
        learned.keep(word)
    }
}
