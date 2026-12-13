import Testing
@testable import SouffleCore

@Suite("CorrectionRestraint")
struct CorrectionRestraintTests {
    private func restrained(_ typed: String, _ corrected: String, _ style: AppStyle) -> String {
        let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
        let reply = CorrectionRestraint.apply(CorrectionReply(shouldCorrect: true, corrected: corrected), to: block, style: style)
        return reply.shouldCorrect ? reply.corrected : typed
    }

    @Test("A chat line keeps its small letters and its open end; its mistakes are still corrected", arguments: [
        ("j'ai pas eu le temps, je fais ça ce soir", "J'ai pas eu le temps, je fais ça ce soir.", "j'ai pas eu le temps, je fais ça ce soir"),
        ("t'es où ? on est déjà au resto", "T'es où ? On est déjà au resto.", "t'es où ? on est déjà au resto"),
        ("jarrive, je cherche une plasse", "J'arrive, je cherche une place.", "j'arrive, je cherche une place"),
        ("ces pas grave, on vera demain", "C'est pas grave, on verra demain", "c'est pas grave, on verra demain"),
    ])
    func chat(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected, .message) == expected)
        #expect(restrained(typed, corrected, .neutral) == expected)
    }

    @Test("An acronym or a brand at the start of a chat line keeps the spelling of the correction", arguments: [
        ("sncf en retard encore ce matin", "SNCF en retard encore ce matin"),
        ("linkedin marche plus chez moi", "LinkedIn marche plus chez moi"),
        ("ok. rdv demain à midi", "ok. RDV demain à midi"),
    ])
    func acronym(typed: String, corrected: String) {
        #expect(restrained(typed, corrected, .message) == corrected)
    }

    @Test("The end of the line stays open after a space, an emoji or a bracket too", arguments: [
        ("j'ai pas eu le temps ", "J'ai pas eu le temps.", "j'ai pas eu le temps "),
        ("trop bien la soirée 😀", "Trop bien la soirée 😀.", "trop bien la soirée 😀"),
        ("on mange ensemble (ou pas)", "On mange ensemble (ou pas).", "on mange ensemble (ou pas)"),
    ])
    func openEnd(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected, .message) == expected)
    }

    @Test("Words added after the last one typed are dropped, not those a missing space had joined", arguments: [
        ("je vous écris concernant le", "je vous écris concernant le projet", "je vous écris concernant le"),
        ("je vous écris concernant le ", "je vous écris concernant le projet.", "je vous écris concernant le "),
        ("je vous écris concernant el", "je vous écris concernant le projet", "je vous écris concernant le"),
        ("on verra ça tout alafin", "on verra ça tout à la fin", "on verra ça tout à la fin"),
        ("je vous écris demain.", "je vous écris demain. Merci", "je vous écris demain."),
    ])
    func addedWords(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected, .message) == expected)
    }

    @Test("The last word gets its agreement at once: the model says it is one, not a completion")
    func agreementAtTheEnd() {
        let typed = "voici les deux voiture"
        let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
        let reply = CorrectionReply(shouldCorrect: true, corrected: "voici les deux voitures",
                                    changes: [.init(from: "voiture", to: "voitures", category: "accord")])
        #expect(CorrectionRestraint.apply(reply, to: block, style: .message).corrected == "voici les deux voitures")
    }

    @Test("A word held back is said, so that the line is asked again once it is finished")
    func heldBack() {
        let typed = "voici les deux voiture"
        let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
        let reply = CorrectionReply(shouldCorrect: true, corrected: "voici les deux voitures")
        #expect(CorrectionRestraint.apply(reply, to: block, style: .message)
                == CorrectionReply(shouldCorrect: false, corrected: "", holdsLastWord: true))
        #expect(CorrectionRestraint.apply(reply, to: block, style: .message, stillTyping: false).corrected == "voici les deux voitures")
    }

    @Test("An opening sign replaced by another is not put twice", arguments: [
        ("\"bonjour\" dit-il au client ce matin", "«\u{00A0}Bonjour\u{00A0}» dit-il au client ce matin"),
        ("- rappeler le fournisseur demain", "– Rappeler le fournisseur demain"),
    ])
    func replacedMarker(typed: String, corrected: String) {
        #expect(restrained(typed, corrected, .document) == corrected)
    }

    @Test("A mail gets its capitals, never a final point: the line may not be finished")
    func mail() {
        #expect(restrained("bonjour Claire, voici le devis", "Bonjour Claire, voici le devis.", .mail) == "Bonjour Claire, voici le devis")
    }

    @Test("A capital inside a sentence is a correction like another")
    func properNoun() {
        #expect(restrained("je pars à lyon demain", "je pars à Lyon demain", .message) == "je pars à Lyon demain")
    }

    @Test("The word being typed is not completed; once it is finished, it is corrected")
    func unfinishedWord() {
        #expect(restrained("je reviens vers vous concernant le proj", "Je reviens vers vous concernant le projet.", .mail)
                == "Je reviens vers vous concernant le proj")
        #expect(restrained("voici les deux voiture ", "voici les deux voitures ", .message) == "voici les deux voitures ")
        #expect(restrained("je cherche un apartement", "je cherche un appartement", .message) == "je cherche un appartement")
    }

    @Test("A list marker stays")
    func listMarker() {
        #expect(restrained("- appeler l'architecte demain", "Appeler l'architecte demain", .document) == "- Appeler l'architecte demain")
        #expect(restrained("- Rappeler le fournisseur", "Rappeler le fournisseur", .message) == "- Rappeler le fournisseur")
    }

    @Test("The space added before a high sign does not break the line")
    func nonBreakingSpace() {
        #expect(restrained("Avez-vous avancé sur le dossier? Merci", "Avez-vous avancé sur le dossier ? Merci", .mail)
                == "Avez-vous avancé sur le dossier\u{00A0}? Merci")
    }

    @Test("A rewrite and a right line are left as they are")
    func untouched() {
        let block = TextBlock(text: "le truc marche pas", utf16Range: 0..<18)
        for reply in [CorrectionReply(shouldCorrect: false, corrected: ""), CorrectionReply(shouldCorrect: true, corrected: "Cet objet dysfonctionne gravement.")] {
            #expect(CorrectionRestraint.apply(reply, to: block, style: .message) == reply)
        }
    }

    @Test("A change whose capital was put back keeps its category")
    func category() {
        let described = [CorrectionReply.Change(from: "jarrive", to: "J'arrive", category: "orthographe")]
        #expect(CorrectionSpan.category(from: "jarrive", to: "j'arrive", in: described) == "orthographe")
    }
}
