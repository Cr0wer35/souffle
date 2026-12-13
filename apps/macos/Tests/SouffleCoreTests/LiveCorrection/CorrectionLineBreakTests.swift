import Foundation
import Testing
@testable import SouffleCore

/// Une correction ne sort jamais de la ligne du curseur. Essais en direct dans Notes : le 2026-12-12 l'acceptation a
/// collé deux lignes ensemble, le 2026-12-13 elle a donné le style du titre à la ligne suivante.
@Suite("Line breaks in a correction")
struct CorrectionLineBreakTests {
    typealias Machine = LiveCorrectionMachine

    /// Un titre et une phrase, avec des fautes sur les deux : l'essai du 2026-12-13.
    static let title = "Les course de la semaines"
    static let body = "les enfant sont aller a la plage"
    static let fixedBody = "Les enfants sont allés à la plage"

    private static func shows(_ actions: [Machine.Action]) -> Bool {
        actions.contains { if case .show = $0 { true } else { false } }
    }

    @Test("Title and body with typos, cursor in the body: only the body is sent, and the edit stays in it")
    func titleUntouched() {
        let field = LiveCorrectionMachineTests.field(Self.title + "\n" + Self.body)
        let bodyStart = field.cursorUTF16 - Self.body.utf16.count
        var machine = Machine()
        let token = LiveCorrectionMachineTests.requesting(&machine, field: field)
        #expect(Self.shows(machine.replyArrived(token: token, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixedBody),
                                                at: 2)))
        guard case .apply(_, let edit, let expected, _) = machine.acceptGesture(swallowedAt: 3).last else {
            Issue.record("no apply")
            return
        }
        #expect(expected == TextBlock(text: Self.body, utf16Range: bodyStart..<field.cursorUTF16))
        #expect(edit.utf16Range.lowerBound >= bodyStart && edit.utf16Range.upperBound <= field.cursorUTF16)
        let local = edit.shifted(by: -bodyStart)
        #expect((Self.body as NSString).replacingCharacters(in: NSRange(local.utf16Range), with: local.replacement) == Self.fixedBody)
    }

    /// La ligne envoyée n'a pas de saut de ligne : une réponse qui en contient un en ajouterait un au champ.
    static let withLineBreak = ["les enfants sont allés\nà la plage", "les enfants sont allés à la plage\n",
                                "les enfants sont allés\r\nà la plage", "les enfants sont allés\u{2028}à la plage"]

    @Test("A reply that adds a line break is refused in every mode, and the filter never rebuilds it", arguments: withLineBreak)
    func added(reply: String) {
        let diff = CorrectionDiff(original: Self.body, corrected: reply)
        #expect(!diff.keepsLineBreaks)
        #expect(diff.covering == nil)
        let correction = CorrectionReply(shouldCorrect: true, corrected: reply)
        let field = LiveCorrectionMachineTests.field(Self.body)
        for mode in CorrectionMode.allCases {
            var machine = Machine(mode: mode)
            let token: UInt64
            if mode == .onDemand {
                guard case .readField(let asked) = machine.acceptGesture(swallowedAt: nil).first else {
                    Issue.record("no read")
                    return
                }
                token = asked
                _ = machine.fieldRead(field, token: token, at: 1)
            } else {
                token = LiveCorrectionMachineTests.requesting(&machine, field: field)
            }
            #expect(machine.replyArrived(token: token, reply: correction, at: 2).isEmpty)
        }
        let block = TextBlock(text: Self.body, utf16Range: 0..<Self.body.utf16.count)
        #expect(CorrectionFilter.apply(correction, to: block, dictionary: ["aller"], memory: CorrectionMemory()) == correction)
    }
}
