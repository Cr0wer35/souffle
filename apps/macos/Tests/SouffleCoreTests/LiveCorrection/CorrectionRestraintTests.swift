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
        ("je vous écris concernant el", "je vous écris concernant le projet", "je vous écris concernant el"),
        ("on se voit aujourdhui", "on se voit aujourd'hui soir", "on se voit aujourdhui"),
        ("il a dit « oui", "il a dit « oui »", "il a dit « oui"),
        ("on mange là (ou pas", "on mange là (ou pas).", "on mange là (ou pas"),
        ("on verra ça tout alafin", "on verra ça tout à la fin", "on verra ça tout à la fin"),
        ("je vous écris demain.", "je vous écris demain. Merci", "je vous écris demain."),
    ])
    func addedWords(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected, .message) == expected)
    }

    /// Relecture du 2026-12-13 : la garde retirait le dernier mot dès que sa correction était bien plus longue.
    @Test("The last word typed never disappears: its correction is kept or refused whole", arguments: [
        ("we should of", "we should have", "we should have"),
        ("je comprends toujours pas pk", "je comprends toujours pas pourquoi", "je comprends toujours pas pourquoi"),
        ("franchement je ne sé", "franchement je ne sais", "franchement je ne sais"),
        ("so where are u", "so where are you", "so where are you"),
        ("merci à vous deux bcp", "merci à vous deux beaucoup", "merci à vous deux beaucoup"),
        ("on se voit ce aprem", "on se voit cet après-midi", "on se voit cet après-midi"),
        ("je sais pas ki c", "je sais pas qui c'est", "je sais pas qui c"),
        ("voici le pr", "voici le projet", "voici le pr"),
        ("on se voit à la reu", "on se voit à la réunion", "on se voit à la reu"),
        ("je pense aux etud", "je pense aux étudiants", "je pense aux etud"),
    ])
    func lastWord(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected, .message) == expected)
    }

    /// Un mot déplacé fait deux changements, un retrait et un ajout : en refuser un seul perdait ou doublait le mot.
    @Test("A word moved to or from the end of the line is neither lost nor doubled", arguments: [
        ("can you tell me where is it", "can you tell me where it is", "can you tell me where it is"),
        ("do you know what time is it", "Do you know what time it is?", "do you know what time it is"),
        ("je veux savoir où est il", "Je veux savoir où il est.", "je veux savoir où il est"),
        ("je vous rappelle au bureau demain", "Demain, je vous rappelle au bureau.", "demain, je vous rappelle au bureau"),
        ("on se voit à midi Claire", "Claire, on se voit à midi.", "Claire, on se voit à midi"),
        ("can you tell me where is it", "can you tell me where it is now", "can you tell me where is it"),
        ("je vous rappelle au bureau demain", "Demain, je vous rappelle au bureau Claire.", "je vous rappelle au bureau demain"),
    ])
    func movedWord(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected, .message) == expected)
    }

    @Test("A sign or an emoji that the model moves is not lost either", arguments: [
        ("trop bien 😂 ce soir", "trop bien ce soir 😂"),
        ("tu viens ? demain", "tu viens demain\u{00A0}?"),
    ])
    func movedSign(typed: String, corrected: String) {
        #expect(restrained(typed, corrected, .message) == corrected)
    }

    @Test("A space typed at the end does not make a correction look like a rewrite", arguments: [
        ("je suis entrain de ", "je suis en train de", "je suis en train de "),
        ("Je voudrai réservé ", "Je voudrais réserver", "Je voudrais réserver "),
    ])
    func spaceAfterShortLine(typed: String, corrected: String, expected: String) {
        #expect(restrained(typed, corrected, .message) == expected)
    }

    /// Demandé par deux relectures : quoi que le modèle déplace, retire, remplace ou ajoute.
    @Test("Whatever the reply, no word is lost or doubled")
    func noWordLostOrDoubled() {
        struct Steps: RandomNumberGenerator {
            var state: UInt64 = 20_261_213
            mutating func next() -> UInt64 {
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return state ^ (state >> 29)
            }
        }
        var random = Steps()
        let vocabulary = ["je", "vais", "voir", "où", "est", "il", "demain", "concern", "concernées", "l'ami", "le", "projet", "pr", "c'est", "a", "à"]
        func count(_ line: String, _ word: String) -> Int {
            line.lowercased().split { " .?…,".contains($0) }.filter { $0 == word }.count
        }
        for _ in 0..<1_000 {
            let typed = (0..<Int.random(in: 4...9, using: &random)).map { _ in vocabulary.randomElement(using: &random)! }
            var answer = typed
            for _ in 0..<Int.random(in: 1...2, using: &random) {
                let word = answer.remove(at: Int.random(in: answer.indices, using: &random))
                switch Int.random(in: 0..<4, using: &random) {
                case 0: break
                case 1: answer.append(word)
                case 2: answer.insert(word, at: 0)
                default: answer.append(vocabulary.randomElement(using: &random)!)
                }
            }
            let line = typed.joined(separator: " "), reply = answer.joined(separator: " ") + (Bool.random(using: &random) ? "." : "")
            let result = restrained(line, reply, .message)
            for word in vocabulary {
                let (old, new) = (count(line, word), count(reply, word))
                #expect((min(old, new)...max(old, new)).contains(count(result, word)), "\(line) | \(reply) | \(result)")
            }
        }
    }

    @Test("A word open on an apostrophe, or a line left on « … », is not finished by the model", arguments: [
        ("hier matin j'ai vu l'", "hier matin j'ai vu l'homme"),
        ("on a prévu d'aller à l'", "on a prévu d'aller à l'école"),
        ("on a prévu d'aller à l’ ", "on a prévu d'aller à l’école"),
        ("pas maintenant, je te rappelle…", "pas maintenant, je te rappelle demain."),
    ])
    func openWord(typed: String, corrected: String) {
        #expect(restrained(typed, corrected, .message) == typed)
        let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
        #expect(!CorrectionRestraint.apply(CorrectionReply(shouldCorrect: true, corrected: corrected), to: block, style: .message,
                                           stillTyping: false).shouldCorrect)
    }

    @Test("A last word corrected into a sign is kept", arguments: [
        ("ça coûte au total 10 e", "ça coûte au total 10 €"), ("une remise d'à peu près 5 pour cent", "une remise d'à peu près 5 %"),
    ])
    func sign(typed: String, corrected: String) {
        #expect(restrained(typed, corrected, .message) == corrected)
    }

    @Test("Spaces at the end do not hide a rewrite from the guard")
    func rewriteBehindSpaces() {
        let typed = "tu viens ya  "
        let reply = CorrectionReply(shouldCorrect: true, corrected: "tu viens il y a !")
        let result = CorrectionRestraint.apply(reply, to: TextBlock(text: typed, utf16Range: 0..<typed.utf16.count), style: .message)
        #expect(!result.shouldCorrect || CorrectionDiff(original: typed, corrected: result.corrected).isRewrite)
    }

    @Test("A model that finishes the sentence: whatever was typed so far, nothing of it is offered")
    func finishedByTheModel() {
        let sentence = "je vous envoie les documents signés par Claire avant vendredi soir"
        for length in 20..<sentence.count {
            let typed = String(sentence.prefix(length))
            let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
            let reply = CorrectionRestraint.apply(CorrectionReply(shouldCorrect: true, corrected: sentence), to: block, style: .message)
            // Une réécriture est rendue telle quelle : la machine la refuse.
            #expect(!reply.shouldCorrect || CorrectionDiff(original: typed, corrected: reply.corrected).isRewrite, "\(typed)")
        }
    }

    @Test("The model calling it an agreement does not let a half-typed word be completed", arguments: [
        ("les personnes concern", "concern", "concernées"), ("elles sont all", "all", "allées"), ("voici les deux voitur", "voitur", "voitures"),
    ])
    func completionCalledAgreement(typed: String, word: String, completed: String) {
        let block = TextBlock(text: typed, utf16Range: 0..<typed.utf16.count)
        let reply = CorrectionReply(shouldCorrect: true, corrected: typed.dropLast(word.count) + completed,
                                    changes: [.init(from: word, to: completed, category: "accord")])
        #expect(CorrectionRestraint.apply(reply, to: block, style: .message)
                == CorrectionReply(shouldCorrect: false, corrected: "", holdsLastWord: true))
    }

    @Test("A name of several capitals at the start of a chat line keeps them all", arguments: [
        ("jean-pierre arive demain", "Jean-Pierre arrive demain"),
        ("paris-nice passe ici", "Paris-Nice passe ici"),
        ("l'oréal recrute encore", "L'Oréal recrute encore"),
    ])
    func hyphenatedName(typed: String, corrected: String) {
        #expect(restrained(typed, corrected, .message) == corrected)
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
        #expect(restrained("1. rappeler le client demin", "Rappeler le client demain", .document) == "1. Rappeler le client demain")
        #expect(restrained("2 choses a voir demain", "Deux choses à voir demain", .document) == "Deux choses à voir demain")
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
