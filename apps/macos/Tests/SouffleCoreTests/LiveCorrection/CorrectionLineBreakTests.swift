import Foundation
import Testing
@testable import SouffleCore

/// Les sauts de ligne d'une correction. Ce que `CorrectionDiff` refuse, vérifié sur le texte qui serait collé : une
/// réponse qui n'a pas les mêmes sauts de ligne ; une réponse où un mot retiré d'une ligne est ajouté sur une autre ;
/// une réponse où une ligne gagne un mot là où une autre en perd un. Ce que cette règle laisse passer est écrit sur
/// `CorrectionDiff.movesWord(betweenLines:)`. Essai en direct du 2026-12-12 dans Notes : la réponse avait remplacé
/// le saut de ligne par une espace, l'acceptation a collé les deux lignes.
@Suite("Line breaks in a correction")
struct CorrectionLineBreakTests {
    typealias Machine = LiveCorrectionMachine

    /// Titre et corps d'une note : un seul saut de ligne, donc un seul paragraphe.
    static let typed = "Courses pour ce soir\nacheter du pian et des pomes"
    static let fixed = "Courses pour ce soir\nacheter du pain et des pommes"

    private static func replyArrived(_ corrected: String, typed: String = typed, mode: CorrectionMode = .suggestion) -> [Machine.Action] {
        var machine = Machine(mode: mode)
        let token = LiveCorrectionMachineTests.requesting(&machine, field: LiveCorrectionMachineTests.field(typed))
        return machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: corrected), at: 2)
    }

    private static func shows(_ actions: [Machine.Action]) -> Bool {
        actions.contains { if case .show = $0 { true } else { false } }
    }

    private static func applies(_ actions: [Machine.Action]) -> Bool {
        actions.contains { if case .apply = $0 { true } else { false } }
    }

    /// Le champ après l'acceptation : `covering` appliqué au texte tapé ; le texte tapé tel quel s'il n'y a rien à coller.
    private static func pasted(_ typed: String, _ reply: String) -> String {
        guard let covering = CorrectionDiff(original: typed, corrected: reply).covering else { return typed }
        return (typed as NSString).replacingCharacters(in: NSRange(covering.utf16Range), with: covering.replacement)
    }

    /// Autour de chaque saut de ligne : le dernier mot de la ligne d'avant et le premier de la ligne d'après. Marqueurs
    /// de liste, numéros, retraits et ponctuation ne comptent pas ; une ligne sans mot donne une chaîne vide.
    private static func wordsAtBreaks(_ text: String) -> [[String]] {
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .map { $0.split(whereSeparator: { !$0.isLetter }).map(String.init) }
        return zip(lines, lines.dropFirst()).map { [$0.last ?? "", $1.first ?? ""] }
    }

    private static func lineBreaks(_ text: String) -> [Character] {
        text.filter(\.isNewline)
    }

    // MARK: refusé

    @Test("A reply that joins the two lines is refused: nothing shown, so nothing to accept")
    func joined() {
        #expect(!Self.shows(Self.replyArrived("Courses pour ce soir acheter du pain et des pommes")))
    }

    @Test("A reply that adds a line break is refused")
    func added() {
        #expect(!Self.shows(Self.replyArrived("Courses pour ce soir\nacheter du pain\net des pommes")))
    }

    /// Autant de lignes, les mêmes séparateurs, la moitié des mots touchés au plus : seul le mot qui change de ligne
    /// fait refuser ces réponses.
    static let wordMoves: [(String, String)] = [
        // Relecture « live fixes » : le mot passe d'une ligne à l'autre, le saut de ligne avec lui.
        ("Courses pour ce\nsoir acheter du pian", "Courses pour ce soir\nacheter du pain"),
        ("abc def\nghi", "abc\ndef ghi"),
        // Relecture « fix pass 2 » : un jeton inchangé au bord de la ligne (marqueur de liste, retrait).
        ("- Courses pour ce\n- soir acheter du pian", "- Courses pour ce soir\n- acheter du pain"),
        ("• Courses pour ce\n• soir acheter du pian", "• Courses pour ce soir\n• acheter du pain"),
        ("> Courses pour ce\n> soir acheter du pian", "> Courses pour ce soir\n> acheter du pain"),
        ("1. Courses pour ce\n2. soir acheter du pian", "1. Courses pour ce soir\n2. acheter du pain"),
        ("  Courses pour ce\n  soir acheter du pian", "  Courses pour ce soir\n  acheter du pain"),
        // Une ponctuation inchangée au bord de la ligne.
        ("Il faut acheter du pain ce.\nsoir et des pommes", "Il faut acheter du pain.\nce soir et des pommes"),
        ("Courses pour ce soir,\nacheter du pian", "Courses pour ce,\nsoir acheter du pain"),
        // Une ligne inchangée entre les deux.
        ("abc def ghi\n \njkl mno", "abc def\n \nghi jkl mno"),
        ("abc def ghi\r\n\r\njkl mno", "abc def\r\n\r\nghi jkl mno"),
        // Le mot part du milieu d'une ligne.
        ("Courses pour ce\nacheter soir du pian", "Courses pour ce soir\nacheter du pain"),
        // Deux mots échangés de part et d'autre : chaque ligne garde son compte de mots.
        ("abc def\nghi jkl", "abc ghi\ndef jkl"),
        ("abc def\nghi jkl", "abc Ghi\nDef jkl"),
        // Le mot déplacé est corrigé en route : ni retiré ni ajouté tel quel, mais une ligne gagne un mot, l'autre en perd un.
        ("Courses pour ce\nsior acheter du pian", "Courses pour ce soir\nacheter du pain"),
        ("- Courses pour ce\n- sior acheter du pian", "- Courses pour ce soir\n- acheter du pain"),
    ]

    @Test("Refused: a word moved to another line as typed (case aside), or respelled while one line gains a word and the other loses one",
          arguments: wordMoves)
    func moved(typed: String, reply: String) {
        let diff = CorrectionDiff(original: typed, corrected: reply)
        #expect(Self.lineBreaks(reply) == Self.lineBreaks(typed))
        #expect(diff.changedWordRatio <= Machine.Timing().maxRewriteRatio)
        #expect(!diff.keepsLineBreaks)
        #expect(diff.covering == nil)
        #expect(Self.wordsAtBreaks(Self.pasted(typed, reply)) == Self.wordsAtBreaks(typed))
        for mode in [CorrectionMode.suggestion, .discreet, .automatic] {
            let actions = Self.replyArrived(reply, typed: typed, mode: mode)
            #expect(!Self.shows(actions) && !Self.applies(actions))
        }
    }

    // MARK: accepté

    /// Chaque mot reste sur sa ligne.
    static let wordsStay: [(String, String)] = [
        (typed, fixed),
        ("Je suis en train de bossé sur le projet.", "Je suis en train de bosser sur le projet."),
        // Une faute de chaque côté du saut de ligne : les mots retirés et les mots ajoutés ne sont pas les mêmes.
        ("Courses pour ce sior\nachter du pain", "Courses pour ce soir\nacheter du pain"),
        ("Courses pour ce sior\r\nachter du pain", "Courses pour ce soir\r\nacheter du pain"),
        // Des fautes sur deux lignes, les marqueurs gardés.
        ("- Courses pour ce sior\n- acheter du pian", "- Courses pour ce soir\n- acheter du pain"),
        ("1. Courses pour ce sior\n2. acheter du pian", "1. Courses pour ce soir\n2. acheter du pain"),
        // Des mots ajoutés aux deux bords, aucun retiré ailleurs (mineur de la relecture « fix pass 2 »).
        ("Je suis allé\nplage demain matin", "Je suis allé à\nla plage demain matin"),
    ]

    @Test("A reply that leaves every word on its line is offered, and the paste gives the reply, line breaks untouched",
          arguments: wordsStay)
    func kept(typed: String, reply: String) {
        let diff = CorrectionDiff(original: typed, corrected: reply)
        #expect(diff.keepsLineBreaks)
        #expect(!diff.changes.contains { $0.replacement.contains(where: \.isNewline) })
        let pasted = Self.pasted(typed, reply)
        #expect(pasted == reply)
        #expect(Self.lineBreaks(pasted) == Self.lineBreaks(typed))
        #expect(Self.shows(Self.replyArrived(reply, typed: typed)))
    }

    @Test("A typo fixed on each side of a line break: one edit, with the line break in it as typed")
    func typosAroundBreak() {
        let diff = CorrectionDiff(original: "Courses pour ce sior\r\nachter du pain", corrected: "Courses pour ce soir\r\nacheter du pain")
        #expect(diff.covering == TextEdit(utf16Range: 16..<28, replacement: "soir\r\nacheter"))
    }

    @Test("Accept: the edit the machine hands over leaves the line break in place")
    func accepted() {
        var machine = Machine()
        let token = LiveCorrectionMachineTests.requesting(&machine, field: LiveCorrectionMachineTests.field(Self.typed))
        #expect(Self.shows(machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed),
                                                at: 2)))
        guard case .apply(_, let edit, let expected, _) = machine.acceptGesture(swallowedAt: 3).last else {
            Issue.record("no apply")
            return
        }
        let local = edit.shifted(by: -expected.utf16Range.lowerBound)
        let result = (Self.typed as NSString).replacingCharacters(in: NSRange(local.utf16Range), with: local.replacement)
        #expect(result == Self.fixed)
    }

    // MARK: filtre

    @Test("Filter: a reply that changes the lines, or moves a word to another line, is left as it is, never rebuilt")
    func filter() {
        let block = TextBlock(text: Self.typed, utf16Range: 100..<(100 + Self.typed.utf16.count))
        let joined = CorrectionReply(shouldCorrect: true, corrected: "Courses pour ce soir acheter du pain et des pommes")
        // « pomes » est au dictionnaire : sans la garde, le filtre recolle le paragraphe sans lui, saut de ligne perdu.
        #expect(CorrectionFilter.apply(joined, to: block, dictionary: ["pomes"], memory: CorrectionMemory()) == joined)

        let list = "- Courses pour ce\n- soir acheter du pian"
        let moved = CorrectionReply(shouldCorrect: true, corrected: "- Courses pour ce soir\n- acheter du pain")
        // « pian » est au dictionnaire : sans la garde, le filtre rend une autre réponse, « soir » toujours déplacé.
        let filtered = CorrectionFilter.apply(moved, to: TextBlock(text: list, utf16Range: 0..<list.utf16.count),
                                              dictionary: ["pian"], memory: CorrectionMemory())
        #expect(filtered == moved)
    }
}
