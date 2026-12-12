import Foundation
import Testing
@testable import SouffleCore

/// Une correction acceptée n'ajoute, n'enlève ni ne déplace jamais un saut de ligne. Essai en direct du 2026-12-12
/// dans Notes : la réponse avait remplacé le saut de ligne par une espace, l'acceptation a collé les deux lignes.
@Suite("Line breaks in a correction")
struct CorrectionLineBreakTests {
    typealias Machine = LiveCorrectionMachine

    /// Titre et corps d'une note : un seul saut de ligne, donc un seul paragraphe.
    static let typed = "Courses pour ce soir\nacheter du pian et des pomes"
    static let fixed = "Courses pour ce soir\nacheter du pain et des pommes"

    private static func replyArrived(_ corrected: String, typed: String = typed) -> [Machine.Action] {
        var machine = Machine()
        let token = LiveCorrectionMachineTests.requesting(&machine, field: LiveCorrectionMachineTests.field(typed))
        return machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: corrected), at: 2)
    }

    private static func shows(_ actions: [Machine.Action]) -> Bool {
        actions.contains { if case .show = $0 { true } else { false } }
    }

    @Test("A reply that joins the two lines is refused: nothing shown, so nothing to accept")
    func joined() {
        #expect(!Self.shows(Self.replyArrived("Courses pour ce soir acheter du pain et des pommes")))
    }

    @Test("A reply that adds a line break is refused")
    func added() {
        #expect(!Self.shows(Self.replyArrived("Courses pour ce soir\nacheter du pain\net des pommes")))
    }

    @Test("A reply that keeps the lines: shown, and the accepted edit leaves the line break in place")
    func kept() {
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

    @Test("A one-line typo is still corrected")
    func oneLine() {
        let typed = "Je suis en train de bossé sur le projet."
        #expect(Self.shows(Self.replyArrived("Je suis en train de bosser sur le projet.", typed: typed)))
    }

    @Test("Diff: no change ever holds a line break; a changed line structure has no edit to paste")
    func diff() {
        let joined = CorrectionDiff(original: Self.typed, corrected: "Courses pour ce soir acheter du pain et des pommes")
        #expect(joined.covering == nil)
        let kept = CorrectionDiff(original: Self.typed, corrected: Self.fixed)
        #expect(!kept.changes.contains { $0.replacement.contains("\n") })
        #expect(kept.covering != nil)
    }

    @Test("Filter: a reply that changes the lines is left as it is, never rebuilt into a join")
    func filter() {
        let block = TextBlock(text: Self.typed, utf16Range: 100..<(100 + Self.typed.utf16.count))
        let joined = CorrectionReply(shouldCorrect: true, corrected: "Courses pour ce soir acheter du pain et des pommes")
        // « pomes » est au dictionnaire : sans la garde, le filtre recolle le paragraphe sans lui, saut de ligne perdu.
        let filtered = CorrectionFilter.apply(joined, to: block, dictionary: ["pomes"], memory: CorrectionMemory())
        #expect(filtered == joined)
    }
}
