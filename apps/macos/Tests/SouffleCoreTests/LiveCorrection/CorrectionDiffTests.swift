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
        #expect(diff.changedWordRatio == 0)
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

    @Test("A rewrite touches most words: high ratio")
    func rewrite() {
        let diff = CorrectionDiff(original: "je vais au marché demain matin",
                                  corrected: "demain, j'irai faire les courses tôt")
        #expect(diff.changedWordRatio > 0.5)
        let typo = CorrectionDiff(original: "je vais au marcher demain matin", corrected: "je vais au marché demain matin")
        #expect(typo.changedWordRatio < 0.2)
    }

    @Test("Shifting an edit moves it into the field")
    func shift() {
        #expect(TextEdit(utf16Range: 2..<5, replacement: "x").shifted(by: 100) == TextEdit(utf16Range: 102..<105, replacement: "x"))
    }
}
