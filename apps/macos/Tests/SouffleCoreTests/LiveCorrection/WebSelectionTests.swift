import Foundation
import Testing
@testable import SouffleCore

/// Les positions et les textes sélectionnés viennent de mesures dans Chrome 2026-12-14, sur une page locale.
@Suite("The selection of a web page, found again from its text")
struct WebSelectionTests {
    private func place(_ selected: String, in value: String, at location: Int?, reported: [Range<Int>] = []) -> String? {
        WebSelection.place(of: selected, in: value, fieldLocation: location, reported: reported)
            .map { (value as NSString).substring(with: NSRange($0)) }
    }

    @Test func severalParagraphsAreReadWithTheirLineBreaks() {
        #expect(place("début je te renvoi saouia demin ici", in: "Bonjour\ndébut je te renvoi sa\noui\na demin ici\nmerci", at: 7)
            == "début je te renvoi sa\noui\na demin ici")
        #expect(place("début je te renvoi sa\na demin ici", in: "début je te renvoi sa\na demin ici\nmerci", at: 0)
            == "début je te renvoi sa\na demin ici")
        #expect(place("début je te renvoi sa• un• deux ici", in: "Salut, début je te renvoi sa\n• un\n• deux ici\nmerci", at: 7)
            == "début je te renvoi sa\n• un\n• deux ici")
    }

    /// Un triple clic va jusqu'au début du paragraphe suivant : son saut de ligne n'est pas à corriger.
    @Test func theLineBreaksAtTheEndsAreLeftOut() {
        #expect(place("début\n", in: "Bonjour\ndébut\nmerci", at: 7) == "début")
        #expect(place("\n\n", in: "Bonjour\n\nmerci", at: 7) == nil)
    }

    /// Une image est dans le texte du champ, pas toujours dans la sélection.
    @Test func imagesAreNotCompared() {
        #expect(place("voila je", in: "voila \u{FFFC}je croit", at: 0) == "voila \u{FFFC}je")
    }

    @Test func theSameWordsElsewhereAreNotTaken() {
        let value = "je te renvoi ça\nje te renvoi sa"
        #expect(WebSelection.place(of: "renvoi", in: value, fieldLocation: 21, reported: []) == 22..<28)
        #expect(WebSelection.place(of: "renvoi", in: value, fieldLocation: 6, reported: []) == 6..<12)
        // Ce que le champ dit avant le texte, ou après : aucun des deux.
        #expect(WebSelection.place(of: "renvoi", in: value, fieldLocation: 15, reported: []) == nil)
        #expect(WebSelection.place(of: "devis", in: value, fieldLocation: 6, reported: []) == nil)
    }

    /// Deux places possibles : seule celle que donne aussi un morceau est sûre. Sinon, aucune.
    @Test func aDoubtIsNeverSettledByChance() {
        let value = "a\na\na\na"
        #expect(WebSelection.place(of: "a", in: value, fieldLocation: 2, reported: []) == nil)
        #expect(WebSelection.place(of: "a", in: value, fieldLocation: 2, reported: [4..<5]) == 4..<5)
        #expect(WebSelection.place(of: "a", in: value, fieldLocation: 2, reported: [2..<3, 4..<5]) == nil)
        #expect(WebSelection.place(of: "a", in: value, fieldLocation: nil, reported: [1..<2]) == nil)
    }

    /// « le devis » sélectionné sur deux styles : le morceau répond 13..<21, d'autres mots.
    @Test func aPieceThatPointsAtOtherWordsIsNotBelieved() {
        #expect(WebSelection.place(of: "le devis", in: "je te envoie le devis demain matin", fieldLocation: 13, reported: [26..<34]) == 13..<21)
    }
}
