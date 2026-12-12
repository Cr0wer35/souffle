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

    @Test("« Discrète » by default; an unknown stored value falls back to it")
    func defaults() {
        #expect(CorrectionMode.default == .discreet)
        #expect(CorrectionMode(storedValue: nil) == .discreet)
        #expect(CorrectionMode(storedValue: "loud") == .discreet)
        #expect(CorrectionMode(storedValue: "onDemand") == .onDemand)
    }

    @Test("Automatique is not offered until its live checks pass: stored, it reads as Discrète, by default and per app")
    func notOffered() {
        #expect(!CorrectionMode.offered.contains(.automatic))
        #expect(CorrectionMode(storedValue: "automatic") == .discreet)
        #expect(AppChoice(storedValue: "automatic") == .mode(.discreet))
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
        #expect(machine.shown(token: 2, at: 2.1).isEmpty)
        #expect(machine.shown(token: 1, at: 2.1) == [.arm(untilSeconds: 2.6)])
        #expect(machine.tick(at: 2.2) == [.arm(untilSeconds: 2.7)])
        let actions = machine.acceptGesture(swallowedAt: nil)
        guard case .apply = actions.last else { Issue.record("not applied"); return }
    }

    @Test("discreet × hidden then shown again (a new suggestion) → it waits for its own display")
    func discreetNewSuggestion() {
        var machine = Self.shownDiscreet()
        _ = machine.shown(token: 1, at: 2.1)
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
        _ = machine.shown(token: 1, at: 2.1)
        let actions = machine.setMode(.onDemand)
        #expect(actions.contains(.hide) && actions.contains(.disarm))
        #expect(!actions.contains { if case .ignored = $0 { true } else { false } })
        #expect(machine.mode == .onDemand)
        #expect(machine.keystroke(at: 5).isEmpty)
        #expect(!machine.needsTick)
    }

    @Test("A suggestion seen and left without accepting is ignored: Esc, expiry, typing, click")
    func ignored() {
        func seen() -> Machine {
            var machine = Self.shownDiscreet()
            _ = machine.shown(token: 1, at: 2.1)
            return machine
        }
        func isIgnored(_ actions: [LiveCorrectionMachine.Action]) -> Bool {
            actions.contains { if case .ignored(let suggestion) = $0 { suggestion.token == 1 } else { false } }
        }
        var esc = seen()
        #expect(isIgnored(esc.dismissGesture()))
        var expired = seen()
        #expect(isIgnored(expired.tick(at: 30)))
        var typed = seen()
        #expect(isIgnored(typed.keystroke(at: 3)))
        var clicked = seen()
        #expect(isIgnored(clicked.focusChanged()))
    }

    @Test("Not ignored: dictation or pause starting (suspend), never seen, or accepted")
    func notIgnored() {
        var suspended = Self.shownDiscreet()
        _ = suspended.shown(token: 1, at: 2.1)
        #expect(suspended.suspend() == [.hide, .disarm])
        var unseen = Self.shownDiscreet()
        #expect(!unseen.keystroke(at: 3).contains { if case .ignored = $0 { true } else { false } })
        var accepted = Self.shownDiscreet()
        _ = accepted.shown(token: 1, at: 2.1)
        let actions = accepted.acceptGesture(swallowedAt: 2.2)
        #expect(!actions.contains { if case .ignored = $0 { true } else { false } })
    }
}
