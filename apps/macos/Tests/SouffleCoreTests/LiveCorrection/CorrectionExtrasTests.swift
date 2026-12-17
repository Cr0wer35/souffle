import Testing
@testable import SouffleCore

@Suite("CorrectionExtras")
struct CorrectionExtrasTests {
    private func restrained(_ typed: String, _ corrected: String, _ extras: CorrectionExtras = .punctuation,
                            stillTyping: Bool = true) -> String {
        let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
        let reply = CorrectionRestraint.apply(CorrectionReply(shouldCorrect: true, corrected: corrected), to: block,
                                              style: .message, extras: extras, stillTyping: stillTyping)
        return reply.shouldCorrect ? reply.corrected : typed
    }

    @Test("Punctuation on: a chat line gets its capital and its final mark", arguments: [
        ("jarrive, je cherche une plasse", "J'arrive, je cherche une place.", "J'arrive, je cherche une place."),
        ("bon du coup on fait quoi", "Bon, du coup, on fait quoi ?", "Bon, du coup, on fait quoi\u{00A0}?"),
        ("so where are you", "So where are you?", "So where are you?"),
        ("on arrive demain ", "On arrive demain.", "On arrive demain. "),
    ])
    func punctuated(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected) == expected)
        #expect(restrained(typed, corrected, []) != expected)
    }

    @Test("A final mark alone waits until it is asked for: every pause would offer one")
    func markAlone() {
        #expect(restrained("On arrive demain", "On arrive demain.") == "On arrive demain")
        #expect(restrained("On arrive demain", "On arrive demain.", stillTyping: false) == "On arrive demain.")
    }

    @Test("No final mark behind a word the model would finish or a sentence it would go on", arguments: [
        ("je reviens vers vous concernant le proj", "Je reviens vers vous concernant le projet.", "Je reviens vers vous concernant le proj"),
        ("je vous écris concernant le", "Je vous écris concernant le projet.", "Je vous écris concernant le"),
        ("hier matin j'ai vu l'", "Hier matin, j'ai vu l'homme.", "Hier matin, j'ai vu l'"),
        ("est-ce que tu pourrais me rappeler dès que", "Est-ce que tu pourrais me rappeler dès que ?", "Est-ce que tu pourrais me rappeler dès que"),
        ("trop bien la soirée 😀", "Trop bien la soirée 😀.", "Trop bien la soirée 😀"),
        ("pas maintenant, je te rappelle…", "Pas maintenant, je te rappelle….", "Pas maintenant, je te rappelle…"),
    ])
    func unfinished(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected) == expected)
    }

    @Test("The missing « ne » passes the guards, without the capital nor the final mark")
    func negation() {
        #expect(restrained("j'ai pas eu le temps", "Je n'ai pas eu le temps.", .negation) == "je n'ai pas eu le temps")
        #expect(restrained("faut pas oublier le devis", "Il ne faut pas oublier le devis.", .negation) == "il ne faut pas oublier le devis")
    }

    @Test("With nothing chosen, the instructions are the ones measured; each choice changes them")
    func prompt() {
        let plain = CorrectionPrompt.system()
        #expect(plain.contains("Never add punctuation at the end"))
        #expect(plain.contains("\"j'ai pas\""))
        #expect(!CorrectionPrompt.system(.punctuation).contains("Never add punctuation at the end"))
        #expect(!CorrectionPrompt.system(.negation).contains("so is spoken French: \"j'ai pas\""))
        #expect(Set([[], .punctuation, .negation, [.punctuation, .negation]].map { CorrectionPrompt.system($0) }).count == 4)
    }

    @Test("Your own instructions only go with a selected text")
    func instructions() {
        #expect(CorrectionPrompt.system().contains("The paragraph is a single line"))
        #expect(!CorrectionPrompt.system().contains("<instructions>"))
        let plain = CorrectionPrompt.system(for: .selection(instructions: ""))
        #expect(plain.contains("Each line starts with its number"))
        #expect(!plain.contains("<instructions>"))
        #expect(CorrectionPrompt.system(for: .selection(instructions: "Toujours vouvoyer")).contains("<instructions>Toujours vouvoyer</instructions>"))
        #expect(CorrectionPrompt.system(for: .selection(instructions: "Toujours vouvoyer")).contains("every \"tu\""))
        #expect(!CorrectionPrompt.system(for: .selection(instructions: "Plus court")).contains("every \"tu\""))
    }
}
