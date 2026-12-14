import Testing
@testable import SouffleCore

/// Les lignes du tableau d'états qui changent avec le mode. Les autres sont celles de `LiveCorrectionMachineTests`
/// (mode `suggestion`), communes à `discreet` et `automatic`.
@Suite("CorrectionMode")
struct CorrectionModeTests {
    typealias Machine = LiveCorrectionMachine
    static let typed = LiveCorrectionMachineTests.typed
    static let fixed = LiveCorrectionMachineTests.fixed
    static let block = TextBlock(text: typed, utf16Range: 1_008..<1_059)

    @Test("« Suggestion » by default; an unknown stored value falls back to it")
    func defaults() {
        #expect(CorrectionMode.default == .suggestion)
        #expect(CorrectionMode(storedValue: nil) == .suggestion)
        #expect(CorrectionMode(storedValue: "loud") == .suggestion)
        #expect(CorrectionMode(storedValue: "onDemand") == .onDemand)
    }

    @Test("Automatique is not offered until its live checks pass: stored, it reads as the default mode, by default and per app")
    func notOffered() {
        #expect(!CorrectionMode.offered.contains(.automatic))
        #expect(CorrectionMode(storedValue: "automatic") == .suggestion)
        #expect(AppChoice(storedValue: "automatic") == .mode(.suggestion))
        for mode in CorrectionMode.offered {
            #expect(CorrectionMode(storedValue: mode.rawValue) == mode)
            #expect(AppChoice(storedValue: mode.rawValue) == .mode(mode))
        }
    }

    @Test("discreet and automatic read after the pause like suggestion; only suggestion arms with the reply")
    func pauseModes() {
        for mode in [CorrectionMode.discreet, .automatic, .suggestion] {
            var machine = Machine(mode: mode)
            _ = machine.keystroke(at: 0)
            #expect(machine.tick(at: 1) == [.readField(token: 1)])
            #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1.1) == [.request(token: 1, block: Self.block)])
            let actions = machine.replyArrived(token: 1, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed), at: 2)
            guard case .show = actions.first else { Issue.record("not shown in \(mode)"); continue }
            #expect(actions.contains(.arm(untilSeconds: 2.5)) == (mode == .suggestion))
        }
    }

    private static func shownDiscreet() -> Machine {
        var machine = Machine(mode: .discreet)
        _ = machine.keystroke(at: 0)
        _ = machine.tick(at: 1)
        _ = machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1.1)
        _ = machine.replyArrived(token: 1, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed), at: 2)
        return machine
    }

    @Test("discreet × not yet on screen → the tap is not armed, the passive gesture applies nothing")
    func discreetHidden() {
        var machine = Self.shownDiscreet()
        #expect(machine.tick(at: 2.1).isEmpty)
        #expect(machine.acceptGesture(swallowedAt: nil).isEmpty)
    }

    @Test("discreet × on screen → armed, renewed by the tick, and the gesture applies")
    func discreetShown() {
        var machine = Self.shownDiscreet()
        #expect(machine.shown(token: 2, at: 2.1, asCard: false).isEmpty)
        #expect(machine.shown(token: 1, at: 2.1, asCard: false) == [.arm(untilSeconds: 2.6)])
        #expect(machine.tick(at: 2.2) == [.arm(untilSeconds: 2.7)])
        let actions = machine.acceptGesture(swallowedAt: nil)
        guard case .apply = actions.last else { Issue.record("not applied"); return }
    }

    @Test("discreet × hidden then shown again (a new suggestion) → it waits for its own display")
    func discreetNewSuggestion() {
        var machine = Self.shownDiscreet()
        _ = machine.shown(token: 1, at: 2.1, asCard: false)
        _ = machine.keystroke(at: 3)
        _ = machine.tick(at: 4)
        _ = machine.fieldRead(LiveCorrectionMachineTests.field(), token: 2, at: 4.1)
        #expect(machine.tick(at: 4.2).isEmpty)
    }

    @Test("onDemand × typing → nothing is read, no tick")
    func onDemandTyping() {
        var machine = Machine(mode: .onDemand)
        #expect(machine.keystroke(at: 0).isEmpty)
        #expect(!machine.needsTick)
        #expect(machine.tick(at: 5).isEmpty)
    }

    @Test("onDemand × right Option → read; the paragraph is requested even without new words")
    func onDemandReads() {
        var machine = Machine(mode: .onDemand)
        _ = machine.keystroke(at: 0)
        #expect(machine.acceptGesture(swallowedAt: nil) == [.readField(token: 1)])
        #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1) == [.request(token: 1, block: Self.block)])
        #expect(machine.needsTick)
    }

    @Test("onDemand × reply → applied at once, nothing shown, the tap never armed")
    func onDemandApplies() {
        var machine = Machine(mode: .onDemand)
        _ = machine.acceptGesture(swallowedAt: nil)
        _ = machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1)
        let actions = machine.replyArrived(token: 1, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed), at: 2)
        let edit = TextEdit(utf16Range: 1_016..<1_044, replacement: "là je suis en train de bosser")
        #expect(actions == [.apply(token: 1, edit: edit, expected: Self.block, cursorAfter: 1_060)])
    }

    @Test("onDemand × applied → the corrected words flash, at their place in the field")
    func onDemandFlash() {
        var machine = Machine(mode: .onDemand)
        _ = machine.acceptGesture(swallowedAt: nil)
        _ = machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1)
        _ = machine.replyArrived(token: 1, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed), at: 2)
        // « là » (8..<10) et « bosser » (31..<37) dans le paragraphe corrigé, qui commence à 1 008.
        let corrected = TextBlock(text: Self.fixed, utf16Range: 1_008..<(1_008 + Self.fixed.utf16.count))
        #expect(machine.applyFinished(token: 1, outcome: .applied, at: 3) == [.flash(ranges: [1_016..<1_018, 1_039..<1_045], in: corrected)])
    }

    @Test("onDemand × nothing to correct, or the same paragraph asked twice → it is asked again, nothing applied")
    func onDemandAgain() {
        var machine = Machine(mode: .onDemand)
        _ = machine.acceptGesture(swallowedAt: nil)
        _ = machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1)
        #expect(machine.replyArrived(token: 1, reply: CorrectionReply(shouldCorrect: false, corrected: ""), at: 2).isEmpty)
        #expect(machine.acceptGesture(swallowedAt: nil) == [.readField(token: 2)])
        #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: 2, at: 3) == [.request(token: 2, block: Self.block)])
    }

    @Test("onDemand × typing during the request → cancelled")
    func onDemandCancel() {
        var machine = Machine(mode: .onDemand)
        _ = machine.acceptGesture(swallowedAt: nil)
        _ = machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1)
        #expect(machine.keystroke(at: 1.5) == [.cancelRequest(token: 1)])
        #expect(!machine.needsTick)
    }

    // MARK: changement de mode et suggestions ignorées

    @Test("setMode × showing → hidden, not counted as ignored (the user refused nothing), then the new mode applies")
    func setMode() {
        var machine = Self.shownDiscreet()
        _ = machine.shown(token: 1, at: 2.1, asCard: false)
        let actions = machine.setMode(.onDemand)
        #expect(actions.contains(.hide) && actions.contains(.disarm))
        #expect(!actions.contains { if case .ignored = $0 { true } else { false } })
        #expect(machine.mode == .onDemand)
        #expect(machine.keystroke(at: 5).isEmpty)
        #expect(!machine.needsTick)
    }

    private static func seen() -> Machine {
        var machine = shownDiscreet()
        _ = machine.shown(token: 1, at: 2.1, asCard: false)
        return machine
    }

    /// Taper sans s'arrêter n'est pas refuser : deux fois, et « a » ne serait plus jamais corrigé (Mathis, 2026-12-13).
    @Test("Only Esc refuses a suggestion: typing on hides it and teaches nothing")
    func ignored() {
        func isIgnored(_ actions: [LiveCorrectionMachine.Action]) -> Bool {
            actions.contains { if case .ignored(let suggestion) = $0 { suggestion.token == 1 } else { false } }
        }
        var esc = Self.seen()
        #expect(isIgnored(esc.escape(at: 3)))
        var typed = Self.seen()
        #expect(typed.keystroke(at: 3) == [.hide, .disarm])
    }

    /// Essai en direct du 2026-12-13 : une capture d'écran faisait partir les soulignements pour de bon.
    @Test("A click, a screenshot, an arrow or another app hides without refusing: the line comes back once typed in")
    func leftWithoutRefusing() {
        let leaves: [(inout Machine) -> [LiveCorrectionMachine.Action]] = [
            { $0.focusChanged() },
            { $0.keystroke(at: 3, kind: .other) },
            // ⌘S peut ouvrir un panneau : le nom de fichier tapé ensuite n'est pas un refus.
            { $0.keystroke(at: 3, kind: .neutral) },
            { $0.plainTab(at: 3, swallowable: false) },
        ]
        for leave in leaves {
            var machine = Self.seen()
            #expect(leave(&machine) == [.hide, .disarm])
            #expect(machine.tick(at: 5).isEmpty) // rien ne repart sans frappe
            _ = machine.keystroke(at: 6)
            #expect(machine.tick(at: 7) == [.readField(token: 2)])
            #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: 2, at: 7.1)
                == [.request(token: 2, block: Self.block)])
        }
    }

    @Test("A click during the request: the line is asked again once typed in")
    func clickDuringRequest() {
        var machine = Machine(mode: .discreet)
        let token = LiveCorrectionMachineTests.requesting(&machine)
        #expect(machine.focusChanged() == [.cancelRequest(token: token)])
        _ = machine.keystroke(at: 6)
        _ = machine.tick(at: 7)
        #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: token + 1, at: 7.1)
            == [.request(token: token + 1, block: Self.block)])
    }

    @Test("The underlines stay until something is done; the card shown in their place hides after 15 s")
    func timeOnScreen() {
        var underlines = Self.seen()
        #expect(underlines.tick(at: 600) == [.arm(untilSeconds: 600.5)])
        #expect(underlines.acceptGesture(swallowedAt: 602).contains { if case .apply = $0 { true } else { false } })
        var card = Self.shownDiscreet()
        _ = card.shown(token: 1, at: 2.1, asCard: true)
        #expect(card.tick(at: 17) == [.arm(untilSeconds: 17.5)])
        #expect(card.tick(at: 17.2) == [.hide, .disarm])
    }

    @Test("Nothing could be placed: the line is not asked again at every pause")
    func notPlaced() {
        var machine = Self.shownDiscreet()
        #expect(machine.dismissGesture() == [.hide, .disarm])
        _ = machine.keystroke(at: 6)
        #expect(machine.tick(at: 7) == [.readField(token: 2)])
        #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: 2, at: 7.1).isEmpty)
    }

    @Test("Not ignored: dictation or pause starting (suspend), never seen, or accepted")
    func notIgnored() {
        var suspended = Self.shownDiscreet()
        _ = suspended.shown(token: 1, at: 2.1, asCard: false)
        #expect(suspended.suspend() == [.hide, .disarm])
        var unseen = Self.shownDiscreet()
        #expect(!unseen.keystroke(at: 3).contains { if case .ignored = $0 { true } else { false } })
        var accepted = Self.shownDiscreet()
        _ = accepted.shown(token: 1, at: 2.1, asCard: false)
        let actions = accepted.acceptGesture(swallowedAt: 2.2)
        #expect(!actions.contains { if case .ignored = $0 { true } else { false } })
    }
}
