import Foundation
import Testing
@testable import SouffleCore

@Suite("CorrectionDiff")
struct CorrectionDiffTests {
    @Test("Identical texts: nothing to change")
    func identical() {
        let diff = CorrectionDiff(original: "Rien à corriger ici.", corrected: "Rien à corriger ici.")
        #expect(diff.isEmpty)
        #expect(diff.covering == nil)
        #expect(!diff.isRewrite)
    }

    @Test("One wrong word: one change, on that word only")
    func oneWord() {
        let diff = CorrectionDiff(original: "je suis en train de bossé sur le projet",
                                  corrected: "je suis en train de bosser sur le projet")
        #expect(diff.changes == [TextEdit(utf16Range: 20..<25, replacement: "bosser")])
        #expect(diff.highlights == [20..<26])
        #expect(diff.covering == diff.changes.first)
    }

    @Test("Two changes: the covering edit spans from the first to the last")
    func covering() {
        let original = "Bon ben la je suis en train de bossé."
        let corrected = "Bon ben là je suis en train de bosser."
        let diff = CorrectionDiff(original: original, corrected: corrected)
        #expect(diff.changes.count == 2)
        #expect(diff.covering == TextEdit(utf16Range: 8..<36, replacement: "là je suis en train de bosser"))
        // Appliquer le remplacement couvrant redonne le texte corrigé.
        let applied = (original as NSString).replacingCharacters(in: NSRange(diff.covering!.utf16Range),
                                                                  with: diff.covering!.replacement)
        #expect(applied == corrected)
    }

    @Test("Inserted words and punctuation")
    func insertion() {
        let diff = CorrectionDiff(original: "tu penses je peux ?", corrected: "tu penses que je peux ?")
        #expect(diff.changes == [TextEdit(utf16Range: 10..<10, replacement: "que ")])
        let comma = CorrectionDiff(original: "rouge tu penses", corrected: "rouge, tu penses")
        #expect(comma.changes == [TextEdit(utf16Range: 5..<5, replacement: ",")])
    }

    @Test("Removed word")
    func removal() {
        let diff = CorrectionDiff(original: "le le chat dort", corrected: "le chat dort")
        #expect(diff.changes.count == 1)
        let applied = ("le le chat dort" as NSString).replacingCharacters(in: NSRange(diff.covering!.utf16Range),
                                                                         with: diff.covering!.replacement)
        #expect(applied == "le chat dort")
    }

    @Test("Apostrophes inside words keep the word whole")
    func apostrophes() {
        let diff = CorrectionDiff(original: "j'aimerais acroi une voiture", corrected: "j'aimerais avoir une voiture")
        #expect(diff.changes == [TextEdit(utf16Range: 11..<16, replacement: "avoir")])
        #expect(Token.split("aujourd’hui").count == 1)
    }

    @Test("Offsets are UTF-16 after an emoji")
    func emoji() {
        let diff = CorrectionDiff(original: "😀 un mot fauxx", corrected: "😀 un mot faux")
        #expect(diff.changes == [TextEdit(utf16Range: 10..<15, replacement: "faux")])
    }

    /// Une ligne courte où presque chaque mot a une faute. La première : essai en direct dans Notes, 2026-12-13.
    static let corrections = [
        ("les enfant sont aller a la plage", "Les enfants sont allés à la plage"),
        ("acheter du pian", "Acheter du pain"),
        ("sa va etre domage", "Ça va être dommage"),
        ("jai pas compri se quil di", "J'ai pas compris ce qu'il dit"),
        ("je sui ariver a lecole", "Je suis arrivé à l'école"),
        ("esque tu vien", "Est-ce que tu viens"),
        ("bjr jesper ke vs alé bi1", "Bjr, j'espère que vous allez bien"),
    ]

    @Test("Many typos on a short line are a correction, not a rewrite", arguments: corrections)
    func correction(typed: String, corrected: String) {
        #expect(!CorrectionDiff(original: typed, corrected: corrected).isRewrite)
    }

    static let rewrites = [
        ("je vais au marché demain matin", "demain, j'irai faire les courses tôt"),
        ("c'est nul ce truc", "ce produit est décevant"),
        ("merci pour ton aide", "Je vous remercie de votre aide"),
        ("on se voit quand", "Quand pourrions-nous nous rencontrer ?"),
        ("les enfants sont à la plage", "The children are at the beach"),
        // Les mots laissés tels quels ne comptent pas : une longue ligne en partie réécrite reste une réécriture.
        ("Bonjour Claire, le devis est prêt depuis hier, je te le balance ce soir et on voit ça après",
         "Bonjour Claire, le devis est prêt depuis hier, vous le recevrez dans la soirée afin d'en discuter ensuite"),
        ("le chat mange la souris", "la souris mange le chat"),
        ("j'ai pas le temps de faire ça", "je n'ai pas le temps de m'en occuper"),
    ]

    @Test("Other words, or another language: a rewrite", arguments: rewrites)
    func rewrite(typed: String, corrected: String) {
        #expect(CorrectionDiff(original: typed, corrected: corrected).isRewrite)
    }

    @Test("Shifting an edit moves it into the field")
    func shift() {
        #expect(TextEdit(utf16Range: 2..<5, replacement: "x").shifted(by: 100) == TextEdit(utf16Range: 102..<105, replacement: "x"))
    }
}
