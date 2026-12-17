import Testing
@testable import SouffleCore

/// Mode « Automatique » : ce qui se corrige seul, et rien d'autre. Prudent pour commencer (lead, 2026-12-12).
@Suite("CorrectionAutomatic")
struct CorrectionAutomaticTests {
    typealias Change = CorrectionReply.Change

    private static func suggestion(_ typed: String, _ fixed: String, _ described: [Change],
                                   cursor: Int? = nil) -> LiveCorrectionMachine.Suggestion {
        let start = 1_000
        return LiveCorrectionMachine.Suggestion(
            token: 4, block: TextBlock(text: typed, utf16Range: start..<(start + typed.utf16.count)), corrected: fixed,
            diff: CorrectionDiff(original: typed, corrected: fixed),
            cursorUTF16: start + (cursor ?? typed.utf16.count), described: described)
    }

    /// Le paragraphe collé seul, ou nil si rien n'est sûr.
    private static func alone(_ typed: String, _ fixed: String, _ described: [Change],
                              neverAlone: [String] = []) -> String? {
        CorrectionAutomatic.split(suggestion(typed, fixed, described), neverAlone: neverAlone)?.alone.corrected
    }

    @Test("Accents and the typographic apostrophe in a finished sentence correct themselves; nothing is left")
    func accents() {
        let typed = "Il est tres content de l'ecole. Ensuite on"
        let fixed = "Il est très content de l’école. Ensuite on"
        let split = CorrectionAutomatic.split(Self.suggestion(typed, fixed, [Change(from: "tres", to: "très", category: "accent"),
                                                                              Change(from: "l'ecole", to: "l’école", category: "accent")]),
                                              neverAlone: [])
        #expect(split?.alone.corrected == fixed)
        #expect(split?.alone.block.text == typed)
        #expect(split?.rest == nil)
    }

    @Test("The sentence being typed is never touched: what follows the last final punctuation stays underlined")
    func sentenceBeingTyped() {
        let typed = "Il est tres content. Ensuite c'est deja"
        let fixed = "Il est très content. Ensuite c’est déjà"
        let split = CorrectionAutomatic.split(Self.suggestion(typed, fixed, [Change(from: "tres", to: "très", category: "accent"),
                                                                              Change(from: "deja", to: "déjà", category: "accent"),
                                                                              Change(from: "c'est", to: "c’est", category: "typographie")]),
                                              neverAlone: [])
        let partial = "Il est très content. Ensuite c'est deja"
        #expect(split?.alone.corrected == partial)
        #expect(split?.rest?.block.text == partial)
        #expect(split?.rest?.block.utf16Range == 1_000..<(1_000 + partial.utf16.count))
        #expect(split?.rest?.corrected == fixed)
        #expect(split?.rest?.token == 4)
        #expect(split?.rest?.diff.isEmpty == false)
    }

    @Test("No final punctuation before the cursor: nothing corrects itself")
    func noFinishedSentence() {
        #expect(Self.alone("Il est tres content", "Il est très content", [Change(from: "tres", to: "très", category: "accent")]) == nil)
        // Ce qui suit le curseur ne compte pas.
        let typed = "Il est tres content. Fin"
        let split = CorrectionAutomatic.split(Self.suggestion(typed, "Il est très content. Fin",
                                                              [Change(from: "tres", to: "très", category: "accent")], cursor: 12),
                                              neverAlone: [])
        #expect(split == nil)
    }

    @Test("The category alone never decides: an « accent » that changes letters is not sure")
    func categoryAlone() {
        #expect(Self.alone("Je vais bossé dessus. Puis", "Je vais bosser dessus. Puis",
                           [Change(from: "bossé", to: "bosser", category: "accent")]) == nil)
    }

    @Test("Only « accent » and « typographie » are trusted; an unknown category is never sure, even with the right shape")
    func unknownCategory() {
        #expect(Self.alone("Il est tres content. Puis", "Il est très content. Puis",
                           [Change(from: "tres", to: "très", category: "orthographe")]) == nil)
        #expect(Self.alone("Il est tres content. Puis", "Il est très content. Puis",
                           [Change(from: "tres", to: "très", category: nil)]) == nil)
        #expect(Self.alone("Il est tres content. Puis", "Il est très content. Puis", []) == nil)
    }

    @Test("No agreement, no conjugation, no comma added alone: they stay underlined")
    func notSure() {
        #expect(Self.alone("Les chat dorment. Puis", "Les chats dorment. Puis",
                           [Change(from: "chat", to: "chats", category: "accord")]) == nil)
        #expect(Self.alone("Une voiture rouge tu penses. Puis", "Une voiture rouge, tu penses. Puis",
                           [Change(from: "rouge tu", to: "rouge, tu", category: "typographie")]) == nil)
    }

    @Test("An accent that turns one word into another stays underlined: a/à, ou/où, a final e/é")
    func homographs() {
        #expect(Self.alone("Il va a Paris. Puis", "Il va à Paris. Puis", [Change(from: "a", to: "à", category: "accent")]) == nil)
        #expect(Self.alone("Tu sais ou il est. Puis", "Tu sais où il est. Puis",
                           [Change(from: "ou", to: "où", category: "accent")]) == nil)
        #expect(Self.alone("J'ai mange tard. Puis", "J'ai mangé tard. Puis",
                           [Change(from: "mange", to: "mangé", category: "accent")]) == nil)
    }

    @Test("Non-breaking spaces before ! ? ; : and a capital at the start of a sentence are sure")
    func typography() {
        #expect(Self.alone("Bonjour ! Puis", "Bonjour\u{00A0}! Puis",
                           [Change(from: "Bonjour !", to: "Bonjour\u{00A0}!", category: "typographie")])
                == "Bonjour\u{00A0}! Puis")
        #expect(Self.alone("Bonjour! Puis", "Bonjour\u{00A0}! Puis",
                           [Change(from: "Bonjour!", to: "Bonjour\u{00A0}!", category: "typographie")])
                == "Bonjour\u{00A0}! Puis")
        #expect(Self.alone("Fini. ensuite on part. Puis", "Fini. Ensuite on part. Puis",
                           [Change(from: "ensuite", to: "Ensuite", category: "typographie")])
                == "Fini. Ensuite on part. Puis")
        #expect(Self.alone("ecole fermée. Puis", "École fermée. Puis", [Change(from: "ecole", to: "École", category: "accent")])
                == "École fermée. Puis")
        // Une majuscule au milieu d'une phrase n'est pas sûre.
        #expect(Self.alone("Je vais a paris. Puis", "Je vais a Paris. Puis",
                           [Change(from: "paris", to: "Paris", category: "typographie")]) == nil)
    }

    @Test("A word of the app's « not alone » list is never sure, whatever its case")
    func neverAloneList() {
        #expect(Self.alone("Il est tres content. Puis", "Il est très content. Puis",
                           [Change(from: "tres", to: "très", category: "accent")], neverAlone: ["Tres"]) == nil)
    }

    @Test("Sure and unsure in the same sentence: only the sure one is pasted, the other is underlined after")
    func mixed() {
        let typed = "Les chat sont tres content. Puis"
        let fixed = "Les chats sont très contents. Puis"
        let split = CorrectionAutomatic.split(Self.suggestion(typed, fixed, [Change(from: "chat", to: "chats", category: "accord"),
                                                                              Change(from: "tres", to: "très", category: "accent"),
                                                                              Change(from: "content", to: "contents", category: "accord")]),
                                              neverAlone: [])
        #expect(split?.alone.corrected == "Les chat sont très content. Puis")
        #expect(split?.alone.diff.changes.count == 1)
        #expect(split?.rest?.corrected == fixed)
        #expect(split?.rest?.diff.changes.count == 2)
    }

    @Test("A period that does not end a sentence (3.5, exemple.com) does not finish it")
    func periodInsideSentence() {
        #expect(Self.alone("Il est tres content de la version 3.5 et", "Il est très content de la version 3.5 et",
                           [Change(from: "tres", to: "très", category: "accent")]) == nil)
        #expect(Self.alone("Il est tres content de exemple.com et", "Il est très content de exemple.com et",
                           [Change(from: "tres", to: "très", category: "accent")]) == nil)
        // Juste avant le curseur, elle finit la phrase.
        #expect(Self.alone("Il est tres content.", "Il est très content.",
                           [Change(from: "tres", to: "très", category: "accent")]) == "Il est très content.")
    }

    @Test("Only non-breaking spaces: removing a space or adding a breaking one is not sure; a narrow one is")
    func onlyNonBreakingSpaces() {
        #expect(Self.alone("Tu viens ? Puis", "Tu viens? Puis",
                           [Change(from: "viens ?", to: "viens?", category: "typographie")]) == nil)
        #expect(Self.alone("Tu viens? Puis", "Tu viens ? Puis",
                           [Change(from: "viens?", to: "viens ?", category: "typographie")]) == nil)
        #expect(Self.alone("Tu viens ? Puis", "Tu viens\u{202F}? Puis",
                           [Change(from: "viens ?", to: "viens\u{202F}?", category: "typographie")])
                == "Tu viens\u{202F}? Puis")
        #expect(Self.alone("Un bon\u{00A0}jour. Puis", "Un bonjour. Puis",
                           [Change(from: "bon\u{00A0}jour", to: "bonjour", category: "typographie")]) == nil)
    }

    @Test("After ⌘Z, the same changes never correct themselves again: spaces, insertions and accents alike")
    func undoneWordsBlock() {
        let cases: [(String, String, Change)] = [
            ("Bonjour! Puis", "Bonjour\u{00A0}! Puis", Change(from: "Bonjour!", to: "Bonjour\u{00A0}!", category: "typographie")),
            ("Bonjour ! Puis", "Bonjour\u{00A0}! Puis", Change(from: "Bonjour !", to: "Bonjour\u{00A0}!", category: "typographie")),
            ("Il est tres content. Puis", "Il est très content. Puis", Change(from: "tres", to: "très", category: "accent")),
        ]
        for (typed, fixed, change) in cases {
            let suggestion = Self.suggestion(typed, fixed, [change])
            guard let split = CorrectionAutomatic.split(suggestion, neverAlone: []) else {
                Issue.record("not sure: \(typed)")
                continue
            }
            let words = CorrectionAutomatic.undoneWords(split.alone)
            #expect(!words.isEmpty)
            #expect(CorrectionAutomatic.split(suggestion, neverAlone: words) == nil)
        }
    }
}
