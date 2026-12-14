import Testing
@testable import SouffleCore

@Suite("Meeting answers")
struct MeetingAnswerTests {
    @Test func anAnswerIsReadAsParagraphsAndBullets() {
        let answer = MeetingAnswer(" Les trois dernières minutes :\n\n- Le devis est accepté.\n• **Claire** s'en occupe.\n")
        #expect(answer.blocks == [.paragraph("Les trois dernières minutes\u{00A0}:"), .bullet("Le devis est accepté."), .bullet("Claire s’en occupe.")])
        #expect(answer.text == "Les trois dernières minutes\u{00A0}:\n\n- Le devis est accepté.\n- Claire s’en occupe.")
        #expect(answer.subject == nil)
        #expect(MeetingAnswer("  \n").isEmpty)
    }

    @Test func aMailHasItsSubjectApart() {
        for colon in [" :", "\u{00A0}:", ":"] {
            let mail = MeetingAnswer("**Objet\(colon)** Lancement le 22 janvier\n\nBonjour,\n\nC'est décidé.")
            #expect(mail.subject == "Lancement le 22 janvier")
            #expect(mail.blocks == [.paragraph("Bonjour,"), .paragraph("C’est décidé.")])
            #expect(mail.text == "Objet\u{00A0}: Lancement le 22 janvier\n\nBonjour,\n\nC’est décidé.")
        }
        #expect(MeetingAnswer("Objet du contrat : le site.").subject == nil)
    }

    @Test func aLongAnswerHasHeadings() {
        let answer = MeetingAnswer("Le lancement passe au 22.\n\n# Ce qui change\n- La date\n## **Qui fait quoi**\n- Claire : l'annonce")
        #expect(answer.blocks == [.paragraph("Le lancement passe au 22."), .heading("Ce qui change"), .bullet("La date"),
                                  .heading("Qui fait quoi"), .bullet("Claire\u{00A0}: l’annonce")])
        #expect(answer.text == "Le lancement passe au 22.\n\nCe qui change\n- La date\n\nQui fait quoi\n- Claire\u{00A0}: l’annonce")
        #expect(MeetingAnswer("#", isWriting: true).isEmpty)
        #expect(MeetingAnswer("##", isWriting: true).isEmpty)
        // Un numéro n'est pas un titre.
        #expect(MeetingAnswer("#3 est réglé").blocks == [.paragraph("#3 est réglé")])
    }

    /// Morceau par morceau, ce qui est montré ne fait que s'allonger : ni étoile, ni tiret seul, ni « Obj » en passant.
    @Test func whatIsShownWhileWritingNeverFlickers() {
        let reply = "Objet : Le 22\n\nBonjour,\n- **Claire** prévient\n- Léo relit\n\n# La suite\n- Le 22"
        var shown = ""
        for count in 1...reply.count {
            let text = MeetingAnswer(String(reply.prefix(count)), isWriting: true).text
            #expect(!text.contains("*"))
            #expect(text.count >= shown.count, "« \(text) » après « \(shown) »")
            shown = text
        }
        #expect(shown == MeetingAnswer(reply).text)
        #expect(MeetingAnswer("Obj", isWriting: true).isEmpty)
        #expect(MeetingAnswer("Obj").blocks == [.paragraph("Obj")])
        #expect(MeetingAnswer("Oui", isWriting: true).blocks == [.paragraph("Oui")])
    }
}
