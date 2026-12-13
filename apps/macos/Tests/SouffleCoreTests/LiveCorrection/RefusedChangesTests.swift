import Testing
@testable import SouffleCore

/// Ce qu'un Échap fait taire, et rien de plus. Relecture du 2026-12-13 : refuser « ca » dans un message le faisait taire
/// dans tous ceux qui commençaient pareil, dans toutes les apps.
@Suite("A refusal holds for its line, not for the next message")
struct RefusedChangesTests {
    typealias Machine = LiveCorrectionMachine

    private static func field(_ text: String, id: Int) -> FieldSnapshot {
        FieldSnapshot(bundleID: "com.tinyspeck.slackmacgap", fieldID: id, text: text, cursorUTF16: text.utf16.count)
    }

    /// Tape la ligne, attend la pause, reçoit sa correction. Vrai si elle est proposée.
    private static func proposes(_ machine: inout Machine, _ typed: String, _ fixed: String, id: Int = 1,
                                 at time: Double) -> Bool {
        _ = machine.keystroke(at: time)
        guard case .readField(let token) = machine.tick(at: time + 1).first else { Issue.record("no read"); return false }
        _ = machine.fieldRead(field(typed, id: id), token: token, at: time + 1.1)
        let reply = CorrectionReply(shouldCorrect: true, corrected: fixed)
        return !machine.replyArrived(token: token, reply: reply, at: time + 2).isEmpty
    }

    /// « ca va bien » refusé dans le champ 1.
    private static func afterRefusal() -> Machine {
        var machine = Machine()
        #expect(proposes(&machine, "ca va bien", "ça va bien", at: 0))
        _ = machine.escape(at: 3)
        return machine
    }

    @Test("Another message that starts with the same word is corrected")
    func otherMessage() {
        var machine = Self.afterRefusal()
        #expect(Self.proposes(&machine, "ca marche pour moi", "ça marche pour moi", at: 10))
    }

    @Test("The same words in another field are corrected")
    func otherField() {
        var machine = Self.afterRefusal()
        #expect(Self.proposes(&machine, "ca va bien merci", "ça va bien merci", id: 2, at: 10))
    }

    @Test("Once the field has been emptied, the same words are a new message", arguments: [0, 1])
    func emptiedField(cursor: Int) {
        var machine = Self.afterRefusal()
        _ = machine.keystroke(at: 10)
        guard case .readField(let token) = machine.tick(at: 11).first else { Issue.record("no read"); return }
        var emptied = Self.field("\n", id: 1)
        emptied.cursorUTF16 = cursor
        #expect(machine.fieldRead(emptied, token: token, at: 11.1).isEmpty)
        #expect(Self.proposes(&machine, "ca va bien merci", "ça va bien merci", at: 20))
    }

    @Test("The line typed on stays refused, also when the refused word was its last")
    func sameLine() {
        var machine = Self.afterRefusal()
        #expect(!Self.proposes(&machine, "ca va bien merci", "ça va bien merci", at: 10))

        var atTheEnd = Machine()
        #expect(Self.proposes(&atTheEnd, "je vais a", "je vais à", at: 0))
        _ = atTheEnd.escape(at: 3)
        #expect(!Self.proposes(&atTheEnd, "je vais a la plage", "je vais à la plage", at: 10))
    }
}
