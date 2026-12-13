import Testing
@testable import SouffleCore

/// La machine en mode « Automatique » : le sûr se colle seul, brille, puis le reste est souligné ; ⌘Z rend le texte.
@Suite("LiveCorrectionMachine automatic")
struct LiveCorrectionAutomaticTests {
    typealias Machine = LiveCorrectionMachine
    typealias Change = CorrectionReply.Change

    static let typed = "Il est tres content. Les chat dorment. Puis on part"
    static let fixed = "Il est très content. Les chats dorment. Puis on part"
    static let reply = CorrectionReply(shouldCorrect: true, corrected: fixed,
                                       changes: [Change(from: "tres", to: "très", category: "accent"),
                                                 Change(from: "chat", to: "chats", category: "accord")])

    /// Réponse arrivée à t = 2 ; rend le jeton et les actions.
    static func replied(_ machine: inout Machine, _ reply: CorrectionReply = reply) -> (UInt64, [Machine.Action]) {
        let token = LiveCorrectionMachineTests.requesting(&machine, field: LiveCorrectionMachineTests.field(typed))
        return (token, machine.replyArrived(token: token, reply: reply, at: 2))
    }

    /// Collage automatique réussi à t = 3.
    static func corrected(_ machine: inout Machine) -> (UInt64, [Machine.Action]) {
        let (token, _) = replied(&machine)
        return (token, machine.applyFinished(token: token, outcome: .applied, at: 3))
    }

    @Test("The reply's sure change is pasted at once through the accept path; nothing is shown before")
    func pastesSure() {
        var machine = Machine(mode: .automatic)
        let (token, actions) = Self.replied(&machine)
        guard actions.count == 1, case .apply(token, let edit, _, _) = actions[0] else {
            Issue.record("expected one apply, got \(actions)")
            return
        }
        #expect(edit.replacement == "très")
    }

    @Test("Once pasted: the words flash, then the rest is underlined after the flash")
    func flashThenRest() {
        var machine = Machine(mode: .automatic)
        let (token, actions) = Self.corrected(&machine)
        guard actions.count == 1, case .flash(_, let corrected) = actions[0] else {
            Issue.record("expected flash, got \(actions)")
            return
        }
        #expect(corrected.text == "Il est très content. Les chat dorment. Puis on part")
        #expect(machine.needsTick)
        #expect(machine.tick(at: 3.5).isEmpty)
        let shown = machine.tick(at: 4)
        guard shown.count == 1, case .show(let rest) = shown[0] else {
            Issue.record("expected the rest, got \(shown)")
            return
        }
        #expect(rest.corrected == Self.fixed)
        #expect(machine.shown(token: token, at: 4.1, asCard: false) == [.arm(untilSeconds: 4.6)])
    }

    @Test("Nothing sure: the suggestion is underlined, as in Discrète")
    func nothingSure() {
        var machine = Machine(mode: .automatic)
        let reply = CorrectionReply(shouldCorrect: true, corrected: "Il est tres content. Les chats dorment. Puis on part",
                                    changes: [Change(from: "chat", to: "chats", category: "accord")])
        let (_, actions) = Self.replied(&machine, reply)
        guard actions.count == 1, case .show = actions[0] else {
            Issue.record("expected show, got \(actions)")
            return
        }
    }

    @Test("A word the app no longer wants corrected alone is underlined instead")
    func neverAlone() {
        var machine = Machine(mode: .automatic)
        machine.neverAlone = ["tres"]
        let (_, actions) = Self.replied(&machine)
        guard actions.count == 1, case .show = actions[0] else {
            Issue.record("expected show, got \(actions)")
            return
        }
    }

    @Test("A keystroke during the paste cancels it, with no Tab to give back")
    func keystrokeCancels() {
        var machine = Machine(mode: .automatic)
        let (token, _) = Self.replied(&machine)
        #expect(machine.keystroke(at: 2.5) == [.cancelApply(token: token)])
    }

    @Test("A keystroke during the flash drops the rest, without counting it as ignored")
    func keystrokeDuringFlash() {
        var machine = Machine(mode: .automatic)
        _ = Self.corrected(&machine)
        #expect(machine.keystroke(at: 3.2).isEmpty)
        #expect(machine.tick(at: 3.5).isEmpty)
    }

    @Test("A refused selection copies nothing: nobody asked for it")
    func refused() {
        var machine = Machine(mode: .automatic)
        let (token, _) = Self.replied(&machine)
        #expect(machine.applyFinished(token: token, outcome: .refused, at: 3).isEmpty)
    }

    @Test("⌘Z as the first key after the paste: reported, the rest leaves without counting as ignored")
    func undo() {
        var machine = Machine(mode: .automatic)
        let (token, _) = Self.corrected(&machine)
        _ = machine.tick(at: 4)
        _ = machine.shown(token: token, at: 4.1, asCard: false)
        let actions = machine.undo(at: 10)
        guard actions.count == 4, Array(actions.prefix(2)) == [.hide, .disarm], case .restoreCaretAfterUndo = actions[2],
              case .undoneAlone(let alone) = actions[3] else {
            Issue.record("expected hide, disarm, restoreCaretAfterUndo, undoneAlone, got \(actions)")
            return
        }
        #expect(alone.block.text == Self.typed)
        #expect(!machine.needsTick)
        // Le paragraphe rendu n'est pas redemandé.
        _ = machine.keystroke(at: 20)
        guard case .readField(let read) = machine.tick(at: 21).first else { Issue.record("no read"); return }
        #expect(machine.fieldRead(LiveCorrectionMachineTests.field(Self.typed), token: read, at: 21.1).isEmpty)
    }

    @Test("⌘Z during the flash undoes too")
    func undoDuringFlash() {
        var machine = Machine(mode: .automatic)
        _ = Self.corrected(&machine)
        let actions = machine.undo(at: 3.5)
        guard actions.count == 2, case .restoreCaretAfterUndo = actions[0], case .undoneAlone = actions[1] else {
            Issue.record("expected restoreCaretAfterUndo, undoneAlone, got \(actions)")
            return
        }
        #expect(machine.tick(at: 4).isEmpty)
    }

    @Test("⌘Z after another key, after 30 s or in another field undoes nothing here and reads nothing")
    func undoOutsideWindow() {
        var late = Machine(mode: .automatic)
        _ = Self.corrected(&late)
        #expect(!late.undo(at: 33.1).contains { if case .undoneAlone = $0 { true } else { false } })

        var typedBefore = Machine(mode: .automatic)
        _ = Self.corrected(&typedBefore)
        _ = typedBefore.keystroke(at: 5)
        #expect(typedBefore.undo(at: 6).isEmpty)

        var moved = Machine(mode: .automatic)
        _ = Self.corrected(&moved)
        _ = moved.focusChanged()
        #expect(moved.undo(at: 6).isEmpty)
        #expect(!moved.needsTick)
    }
}
