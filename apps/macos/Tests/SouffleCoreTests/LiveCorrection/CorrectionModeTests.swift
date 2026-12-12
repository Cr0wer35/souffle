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

    @Test("discreet and automatic run the same machine as suggestion: read after the pause, show, arm")
    func pauseModes() {
        for mode in [CorrectionMode.discreet, .automatic, .suggestion] {
            var machine = Machine(mode: mode)
            _ = machine.keystroke(at: 0)
            #expect(machine.tick(at: 1) == [.readField(token: 1)])
            #expect(machine.fieldRead(LiveCorrectionMachineTests.field(), token: 1, at: 1.1) == [.request(token: 1, block: Self.block)])
            let actions = machine.replyArrived(token: 1, reply: CorrectionReply(shouldCorrect: true, corrected: Self.fixed), at: 2)
            #expect(actions.count == 2)
            #expect(actions.last == .arm(untilSeconds: 2.5))
        }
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
        #expect(machine.applyFinished(token: 1, outcome: .applied) == [.flash(ranges: [1_016..<1_018, 1_039..<1_045])])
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
}
